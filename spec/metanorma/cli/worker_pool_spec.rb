# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"

RSpec.describe Metanorma::Cli::WorkerPool do
  describe ".workers and .enabled?" do
    around do |example|
      saved = ENV.fetch("METANORMA_RACTOR_WORKERS", nil)
      example.run
    ensure
      ENV["METANORMA_RACTOR_WORKERS"] = saved
    end

    it "is disabled by default" do
      ENV.delete("METANORMA_RACTOR_WORKERS")
      expect(described_class.workers).to eq(0)
      expect(described_class.enabled?).to be(false)
    end

    it "reads the worker count from METANORMA_RACTOR_WORKERS" do
      ENV["METANORMA_RACTOR_WORKERS"] = "4"
      expect(described_class.workers).to eq(4)
      expect(described_class.enabled?)
        .to eq(Fractor::RUBY_4_0_OR_HIGHER &&
               described_class.ractor_gc_safe?)
    end

    it "treats a non-positive worker count as disabled" do
      ENV["METANORMA_RACTOR_WORKERS"] = "0"
      expect(described_class.enabled?).to be(false)
    end

    it "is disabled on a Ruby without fractor side-channel ports" do
      ENV["METANORMA_RACTOR_WORKERS"] = "4"
      stub_const("Fractor::RUBY_4_0_OR_HIGHER", false)
      expect(described_class.enabled?).to be(false)
    end

    it "is disabled on Windows Ruby before 4.1 (ruby/ruby#21537)" do
      ENV["METANORMA_RACTOR_WORKERS"] = "4"
      stub_const("Fractor::RUBY_4_0_OR_HIGHER", true)
      stub_const("RUBY_PLATFORM", "x64-mingw-ucrt")
      stub_const("RUBY_VERSION", "4.0.10")
      expect(described_class.enabled?).to be(false)
    end

    it "is enabled on Windows Ruby 4.1" do
      ENV["METANORMA_RACTOR_WORKERS"] = "4"
      stub_const("Fractor::RUBY_4_0_OR_HIGHER", true)
      stub_const("RUBY_PLATFORM", "x64-mingw-ucrt")
      stub_const("RUBY_VERSION", "4.1.0")
      expect(described_class.enabled?).to be(true)
    end
  end

  describe ".use_pool?" do
    around do |example|
      saved = ENV.fetch("METANORMA_RACTOR_WORKERS", nil)
      example.run
    ensure
      ENV["METANORMA_RACTOR_WORKERS"] = saved
    end

    it "pools a run of several documents" do
      ENV["METANORMA_RACTOR_WORKERS"] = "3"
      stub_const("Fractor::RUBY_4_0_OR_HIGHER", true)
      stub_const("RUBY_PLATFORM", "x86_64-linux")
      expect(described_class.use_pool?(2)).to be(true)
      expect(described_class.use_pool?(73)).to be(true)
    end

    it "keeps a single document on the sequential path" do
      ENV["METANORMA_RACTOR_WORKERS"] = "3"
      stub_const("Fractor::RUBY_4_0_OR_HIGHER", true)
      stub_const("RUBY_PLATFORM", "x86_64-linux")
      expect(described_class.use_pool?(1)).to be(false)
    end

    it "pools nothing while the pool is disabled" do
      ENV["METANORMA_RACTOR_WORKERS"] = "0"
      stub_const("Fractor::RUBY_4_0_OR_HIGHER", true)
      expect(described_class.use_pool?(2)).to be(false)
    end
  end

  describe Metanorma::Cli::WorkerPool::CompileWork do
    it "exposes the per-job side-channel ports" do
      ports = { events: :events_port, log: :log_port }
      work = described_class.new(file: "a.adoc", options: { a: 1 },
                                 ports: ports)
      expect(work.file).to eq("a.adoc")
      expect(work.options).to eq({ a: 1 })
      expect(work.events_port).to eq(:events_port)
      expect(work.log_port).to eq(:log_port)
    end

    it "defaults to an empty port map" do
      work = described_class.new(file: "a.adoc", options: {})
      expect(work.events_port).to be_nil
      expect(work.log_port).to be_nil
    end

    it "exposes the Precono options" do
      work = described_class.new(file: "a.adoc", options: {},
                                 ports: { precono: :precono_port },
                                 precono: { level: "debug",
                                            diagnostics: true })
      expect(work.precono_port).to eq(:precono_port)
      expect(work.precono_level).to eq("debug")
      expect(work.diagnostics?).to be(true)
    end

    it "defaults the Precono options off" do
      work = described_class.new(file: "a.adoc", options: {})
      expect(work.precono_port).to be_nil
      expect(work.precono_level).to be_nil
      expect(work.diagnostics?).to be(false)
    end
  end

  describe "#compile" do
    it "returns no results for an empty job list" do
      expect(described_class.new(workers: 2).compile([])).to eq([])
    end
  end
end
# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
