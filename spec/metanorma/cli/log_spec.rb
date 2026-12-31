# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"
require "precono"
require "json"

# A real sink object collecting the Precono events delivered to it.
class CliLogCollectingSink
  attr_reader :events

  def initialize
    @events = []
  end

  def call(event)
    @events << event
  end
end

# The CLI's output boundary: UI and the command output writers emit Precono
# events on the metanorma.cli channels; the console sink renders them to
# stdout/stderr and --log-jsonl captures CLI and compile events alike.
RSpec.describe Metanorma::Cli::Log do
  around do |example|
    example.run
  ensure
    described_class.reset!
  end

  def capture_sink
    sink = CliLogCollectingSink.new
    described_class.configure do |config|
      config.channel("metanorma.cli*").sink = sink
    end
    sink
  end

  it "declares a valid Precono profile with the CLI channels" do
    expect(Precono.validate_profile(described_class::PROFILE)).to be_empty
    expect(described_class::PROFILE["source"]).to eq("metanorma_cli")
    names = described_class.precono_channels.map { |c| c["name"] }
    expect(names).to contain_exactly("metanorma.cli", "metanorma.cli.progress")
  end

  it "routes say and info to stdout through the console sink" do
    out, err = capture_io do
      described_class.install!
      Metanorma::Cli::UI.say("hello")
      Metanorma::Cli::UI.info("working")
    end

    expect(out).to eq("hello\n[info]: working\n")
    expect(err).to eq("")
  end

  it "routes warn and error to stderr through the console sink" do
    out, err = capture_io do
      described_class.install!
      Metanorma::Cli::UI.warn("careful")
      Metanorma::Cli::UI.error("broken")
    end

    expect(out).to eq("")
    expect(err).to eq("careful\nbroken\n")
  end

  it "renders UI.table rows through the CLI channel" do
    out, = capture_io do
      described_class.install!
      Metanorma::Cli::UI.table(%w[Type Input], [%w[iso asciidoc]])
    end

    expect(out.lines.first).to include("Type", "Input")
    expect(out.lines[1]).to include("iso", "asciidoc")
  end

  it "emits UI messages as Precono log events on metanorma.cli" do
    sink = capture_sink
    out, = capture_io do
      Metanorma::Cli::UI.say("hello")
      Metanorma::Cli::UI.warn("careful")
    end

    expect(out).to eq("")
    expect(sink.events.map(&:channel).uniq).to eq(["metanorma.cli"])
    expect(sink.events.map(&:level)).to eq(%w[info warn])
    expect(sink.events.map(&:message)).to eq(%w[hello careful])
    sink.events.each do |event|
      expect(Precono.validate("log_event", event.to_h)).to be_empty
    end
  end

  it "emits progress writer lines on metanorma.cli.progress" do
    sink = capture_sink
    described_class.progress_io.puts("[1/1 100%] a.adoc (0.1s)")

    event = sink.events.last
    expect(event.channel).to eq("metanorma.cli.progress")
    expect(event.message).to eq("[1/1 100%] a.adoc (0.1s)")
    expect(Precono.validate("log_event", event.to_h)).to be_empty
  end

  it "writes CLI and progress events to the --log-jsonl sink" do
    dir = Dir.mktmpdir("cli-log-")
    log = File.join(dir, "log.jsonl")
    described_class.install!
    precono = Metanorma::Cli::PreconoOutput.new(log_jsonl: log)
    precono.start
    capture_io do
      Metanorma::Cli::UI.say("cli message")
      described_class.progress("progress line")
    end
    precono.finish

    events = File.readlines(log).map { |line| JSON.parse(line) }
    expect(events.map { |event| event["channel"] }.uniq)
      .to include("metanorma.cli", "metanorma.cli.progress")
    expect(events.map { |event| event["message"] })
      .to include("cli message", "progress line")
    events.each do |event|
      expect(Precono.validate("log_event", event)).to be_empty
    end

    out, = capture_io { Metanorma::Cli::UI.say("after finish") }
    expect(out).to eq("after finish\n")
  ensure
    FileUtils.rmtree(dir) if dir
  end

  it "maps CLI errors to Precono diagnostics with CLI_* codes" do
    cases = {
      Metanorma::Cli::Errors::FileNotFoundError => "CLI_FILE_NOT_FOUND",
      Metanorma::Cli::Errors::InvalidArgumentsError => "CLI_INVALID_ARGUMENTS",
      Metanorma::Cli::Errors::CompilationError => "CLI_COMPILATION_ERROR",
      Metanorma::Cli::Errors::FatalCompilationError =>
        "CLI_FATAL_COMPILATION",
    }
    list_errors = [Metanorma::Cli::Errors::CompilationError,
                   Metanorma::Cli::Errors::FatalCompilationError]
    cases.each do |klass, code|
      error =
        list_errors.include?(klass) ? klass.new(["boom"]) : klass.new("boom")
      diagnostic = described_class.diagnostic_for(error)

      expect(diagnostic.code).to eq(code)
      expect(diagnostic.source).to eq("metanorma_cli")
      expect(diagnostic.severity).to eq("error")
      expect(Precono.validate("diagnostic", diagnostic.to_h)).to be_empty
    end
  end

  it "maps an unknown CLI error to CLI_ERROR" do
    diagnostic = described_class.diagnostic_for(StandardError.new("boom"))

    expect(diagnostic.code).to eq("CLI_ERROR")
  end
end

# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
