# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"
require "json"
require "precono"

RSpec.describe Metanorma::Cli::Log do
  after { Metanorma::Log.reset! }

  describe "the CLI's Precono provider profile" do
    it "validates against the Precono schema" do
      expect(Precono.validate_profile(described_class::PROFILE)).to be_empty
    end

    it "declares the output and progress channels under the CLI source" do
      names = described_class.channels.map(&:name)
      expect(names).to eq(%w[metanorma_cli.output metanorma_cli.progress])
      described_class.channels.each do |channel|
        expect(channel.source).to eq("metanorma_cli")
        expect(channel.schema_version).to eq(Precono::SCHEMA_VERSION)
      end
    end

    it "rejects an unknown CLI channel" do
      expect { described_class.channel("metanorma_cli.nope") }
        .to raise_error(ArgumentError, /unknown CLI Precono channel/)
    end
  end

  describe "output routing" do
    it "renders info events on stdout and warn/error on stderr" do
      Metanorma::Cli::UI.say("hello")
      Metanorma::Cli::UI.info("working")
      Metanorma::Cli::UI.warn("careful")
      Metanorma::Cli::UI.error("broken")

      expect($stdout.string).to eq("hello\n[info]: working\n")
      expect($stderr.string).to eq("careful\nbroken\n")
    end

    it "emits a valid Precono::LogEvent on the output channel" do
      events = []
      Metanorma::Log.configure { |c| c.sink = ->(event) { events << event } }

      described_class.info("a message")

      expect(events.size).to eq(1)
      event = events.first
      expect(event).to be_a(Precono::LogEvent)
      expect(event.channel).to eq("metanorma_cli.output")
      expect(event.level).to eq("info")
      expect(event.message).to eq("a message")
      expect(Precono.validate("log_event", event.to_h)).to be_empty
    end

    it "keeps the host's configured sinks instead of adding a console" do
      events = []
      Metanorma::Log.configure { |c| c.sink = ->(event) { events << event } }

      described_class.warn("only to the host sink")

      expect(events.map(&:message)).to eq(["only to the host sink"])
      expect($stderr.string).to eq("")
    end

    it "emits progress events on the CLI progress channel" do
      events = []
      Metanorma::Log.configure { |c| c.sink = ->(event) { events << event } }

      described_class.logger(described_class::PROGRESS_CHANNEL)
        .info("[1/1 100%] done")

      expect(events.first.channel).to eq("metanorma_cli.progress")
    end

    it "writes a report through Log.emit to an IO when given" do
      io = StringIO.new

      described_class.emit("report line", io)

      expect(io.string).to eq("report line\n")
      expect($stdout.string).to eq("")
    end

    it "writes a report through Log.emit as one CLI channel event" do
      events = []
      Metanorma::Log.configure { |c| c.sink = ->(event) { events << event } }

      described_class.emit("line one\nline two\n")

      expect(events.first.message).to eq("line one\nline two")
    end
  end

  describe "--log-jsonl coverage of CLI channels" do
    let(:dir) { Dir.mktmpdir("cli-log-") }

    after { FileUtils.rmtree(dir) }

    it "streams CLI channel events to the JSONL file with compile events" do
      path = File.join(dir, "log.jsonl")
      output = Metanorma::Cli::PreconoOutput.new(log_jsonl: path,
                                                 log_level: "info")
      output.start
      Metanorma::Cli::UI.info("compiling")
      described_class.logger(described_class::PROGRESS_CHANNEL)
        .info("[1/1 100%] done")
      output.finish

      records = File.readlines(path).map { |line| JSON.parse(line) }
      channels = records.map { |record| record["channel"] }
      expect(channels).to include("metanorma_cli.output",
                                  "metanorma_cli.progress")
      records.each do |record|
        expect(Precono.validate("log_event", record)).to be_empty
      end
    end
  end
end
# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
