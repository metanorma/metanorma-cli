# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"
require "tmpdir"
require "json"
require "time"
require "precono"

RSpec.describe Metanorma::Cli::PreconoOutput do
  let(:dir) { Dir.mktmpdir("precono-output-") }

  after { FileUtils.rmtree(dir) }

  def output_path(name)
    File.join(dir, name)
  end

  def diagnostic(code)
    Precono::Diagnostic.new(
      code: code, severity: "warning", message: "test message",
      source: "metanorma"
    )
  end

  def log_event(message)
    Precono::LogEvent.new(
      timestamp: Time.now.utc.iso8601(3), channel: "metanorma.compile",
      level: "warn", message: message,
      attributes: { "metanorma.phase" => "semantic" }
    )
  end

  describe "option parsing" do
    it "is disabled without the jsonl options" do
      output = described_class.new({})
      expect(output.enabled?).to be(false)
      expect(output.diagnostics?).to be(false)
      expect(output.log?).to be(false)
      expect(output.log_level).to eq("info")
      expect(output.worker_log_level).to be_nil
    end

    it "reads the diagnostics and log paths" do
      output = described_class.new(
        diagnostics_jsonl: output_path("d.jsonl"),
        log_jsonl: output_path("l.jsonl"),
      )
      expect(output.enabled?).to be(true)
      expect(output.diagnostics?).to be(true)
      expect(output.log?).to be(true)
      expect(output.diagnostics_path).to eq(output_path("d.jsonl"))
      expect(output.log_path).to eq(output_path("l.jsonl"))
      expect(output.worker_log_level).to eq("info")
    end

    it "normalises the log level" do
      expect(described_class.new(log_level: "DEBUG").log_level).to eq("debug")
      expect(described_class.new(log_level: "warning").log_level).to eq("warn")
    end

    it "rejects an unknown log level" do
      expect { described_class.new(log_level: "loud") }
        .to raise_error(Metanorma::Cli::Errors::InvalidArgumentsError,
                        /Unknown --log-level/)
    end
  end

  describe "#start / #finish" do
    it "wires the Precono channels to the log file and restores them" do
      output = described_class.new(log_jsonl: output_path("log.jsonl"),
                                   log_level: "debug")
      output.start
      sinks = Metanorma::Log.configuration.sinks_for("metanorma.compile")
      expect(sinks.size).to eq(1)
      expect(sinks.first).to be_a(Metanorma::Cli::PreconoOutput::LogFileHandler)
      expect(Metanorma::Log.configuration.level_for("metanorma.compile"))
        .to eq("debug")
      output.finish
      expect(Metanorma::Log.configuration.sinks_for("metanorma.compile").first)
        .to be_a(Metanorma::Log::NullHandler)
    end

    it "does nothing without --log-jsonl" do
      output = described_class.new({})
      output.start
      expect(output.add_log_event(log_event("x"))).to be(output)
      output.finish
      expect(Dir.children(dir)).to be_empty
    end
  end

  describe "#add_diagnostics" do
    it "writes each diagnostic as a valid Precono JSON line" do
      output = described_class.new(diagnostics_jsonl: output_path("diag.jsonl"))
      output.start
      output.add_diagnostics([diagnostic("STANDOC_1"),
                              diagnostic("GB_1").to_h])
      output.finish
      lines = File.readlines(output_path("diag.jsonl"))
      expect(lines.size).to eq(2)
      expect(lines.map { |line| JSON.parse(line)["code"] })
        .to eq %w[STANDOC_1 GB_1]
      lines.each do |line|
        parsed = JSON.parse(line)
        expect(Precono.validate("diagnostic", parsed)).to be_empty
      end
    end

    it "writes nothing without --diagnostics-jsonl" do
      output = described_class.new({})
      output.add_diagnostics([diagnostic("STANDOC_1")])
      output.finish
      expect(Dir.children(dir)).to be_empty
    end
  end

  describe "#add_log_event" do
    it "appends Precono::LogEvent records as valid JSON lines" do
      output = described_class.new(log_jsonl: output_path("log.jsonl"))
      output.start
      output.add_log_event(log_event("Stage semantic"))
      output.add_log_events([log_event("Compile total")])
      output.finish
      lines = File.readlines(output_path("log.jsonl"))
      expect(lines.size).to eq(2)
      first = JSON.parse(lines.first)
      expect(first["channel"]).to eq("metanorma.compile")
      expect(first["message"]).to eq("Stage semantic")
      lines.each do |line|
        expect(Precono.validate("log_event", JSON.parse(line))).to be_empty
      end
    end
  end
end
# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
