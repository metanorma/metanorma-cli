# frozen_string_literal: true

require "spec_helper"

RSpec.describe Metanorma::Cli::WorkerPool do
  describe ".workers and .enabled?" do
    around do |example|
      saved = ENV["METANORMA_RACTOR_WORKERS"]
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
      expect(described_class.enabled?).to be(true)
    end

    it "treats a non-positive worker count as disabled" do
      ENV["METANORMA_RACTOR_WORKERS"] = "0"
      expect(described_class.enabled?).to be(false)
    end
  end

  describe "#compile" do
    it "returns no results for an empty job list" do
      expect(described_class.new(workers: 2).compile([])).to eq([])
    end
  end
end
