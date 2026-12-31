# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations

require "spec_helper"
require "precono"
require "json"

# Real small compiler stand-in (no mocks) for the runner specs.
class RunnerTestCompiler
  class << self
    attr_accessor :errors_by_file, :diagnostics_by_file, :calls

    def reset!
      @errors_by_file = {}
      @diagnostics_by_file = {}
      @calls = []
    end

    def compile(file, options)
      calls << [file, options]
      Array(errors_by_file[file])
    end
  end

  attr_reader :diagnostics

  def initialize(file, _options)
    @file = file
  end

  def compile
    @diagnostics = Array(self.class.diagnostics_by_file[@file])
    Array(self.class.errors_by_file[@file])
  end
end

RSpec.describe Metanorma::Cli::Compile::Runner do
  before { RunnerTestCompiler.reset! }

  def runner(options = {}, io: StringIO.new)
    described_class.new(
      options, compiler: RunnerTestCompiler, io: io, env: {}, workers: 0
    )
  end

  def diagnostic
    Precono::Diagnostic.new(
      code: "TEST_1", severity: "warning", message: "note",
      source: "metanorma"
    )
  end

  describe "#run" do
    it "emits the completion line and summary for a single document" do
      io = StringIO.new

      results = runner({ type: "iso" }, io: io).run(["a.adoc"])

      expect(results.map(&:file)).to eq(["a.adoc"])
      expect(io.string).to include("[1/1 100%]")
      expect(io.string).to include("a.adoc (")
      expect(io.string).to include("1 documents compiled")
      expect(RunnerTestCompiler.calls.size).to eq(1)
    end

    it "builds jobs from the run options" do
      jobs = runner({ no_valid: true }).build_jobs(["a.adoc"])

      expect(jobs.size).to eq(1)
      expect(jobs.first.file).to eq("a.adoc")
      expect(jobs.first.options.no_valid?).to be(true)
    end

    it "raises every document's errors once as CompilationError" do
      RunnerTestCompiler.errors_by_file = {
        "a.adoc" => ["first"], "b.adoc" => %w[second third]
      }
      expect do
        runner.run(%w[a.adoc b.adoc])
      end.to raise_error(Metanorma::Cli::Errors::CompilationError) do |error|
        expect(error.errors).to eq(%w[first second third])
      end
    end

    it "collects each document's diagnostics into --diagnostics-jsonl" do
      dir = Dir.mktmpdir("runner-diag-")
      path = File.join(dir, "diag.jsonl")
      RunnerTestCompiler.diagnostics_by_file = {
        "a.adoc" => [diagnostic],
        "b.adoc" => [diagnostic, diagnostic],
      }
      options = { type: "iso", diagnostics_jsonl: path }

      runner(options).run(%w[a.adoc b.adoc])

      lines = File.readlines(path).map { |line| JSON.parse(line) }
      expect(lines.size).to eq(3)
      expect(lines.map { |line| line["code"] }.uniq).to eq(["TEST_1"])
      lines.each do |line|
        expect(Precono.validate("diagnostic", line)).to be_empty
      end
    ensure
      FileUtils.rmtree(dir) if dir
    end

    it "returns no results for an empty document list" do
      expect(runner.run([])).to eq([])
      expect(RunnerTestCompiler.calls).to be_empty
    end
  end
end

# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
