# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations

require "spec_helper"

# Real small compiler stand-in (no mocks): records the jobs it compiles and
# returns configured errors/diagnostics.
class ExecutorTestCompiler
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

  def initialize(file, options)
    @file = file
    @options = options
  end

  def compile
    self.class.calls << [@file, :instance]
    @diagnostics = Array(self.class.diagnostics_by_file[@file])
    Array(self.class.errors_by_file[@file])
  end
end

# Records progress events for the parity assertions.
class ProgressEventRecorder
  attr_reader :events

  def initialize
    @events = []
  end

  def record(event)
    @events << event
  end
end

# A real in-memory pool transport: returns per-job hash results and emits
# the pool event protocol.
class RecordingPool
  attr_reader :jobs, :progress

  def initialize(errors_by_file)
    @errors_by_file = errors_by_file
  end

  def compile(jobs, progress: nil)
    @jobs = jobs
    @progress = progress
    jobs.map do |job|
      file = job[:file]
      progress&.record([:started, file, "pool"])
      errors = Array(@errors_by_file[file])
      progress&.record([:done, file, errors])
      { file: file, errors: errors, diagnostics: [] }
    end
  end
end

RSpec.describe Metanorma::Cli::Compile do
  before { ExecutorTestCompiler.reset! }

  let(:job_options) { Metanorma::Cli::CompileOptions.new(type: "iso") }

  def job(file, options = job_options)
    Metanorma::Cli::Compile::Job.new(file: file, options: options)
  end

  describe Metanorma::Cli::Compile::SequentialExecutor do
    it "compiles the jobs and emits started/done events" do
      ExecutorTestCompiler.errors_by_file = { "b.adoc" => ["boom"] }
      recorder = ProgressEventRecorder.new
      executor = described_class.new(compiler: ExecutorTestCompiler)

      results = executor.compile([job("a.adoc"), job("b.adoc")],
                                 progress: recorder)

      expect(recorder.events).to eq(
        [
          [:started, "a.adoc", "sequential"],
          [:done, "a.adoc", []],
          [:started, "b.adoc", "sequential"],
          [:done, "b.adoc", ["boom"]],
        ],
      )
      expect(results.map(&:file)).to eq(%w[a.adoc b.adoc])
      expect(results.map(&:errors)).to eq([[], ["boom"]])
      expect(results.map(&:ok?)).to eq([true, false])
    end

    it "collects diagnostics through a compiler instance when requested" do
      ExecutorTestCompiler.diagnostics_by_file = {
        "a.adoc" => [Precono::Diagnostic.new(
          code: "TEST_1", severity: "warning", message: "note",
          source: "metanorma"
        )],
      }
      options = Metanorma::Cli::CompileOptions.new(
        type: "iso", diagnostics_jsonl: "diag.jsonl",
      )
      executor = described_class.new(compiler: ExecutorTestCompiler)

      results = executor.compile([job("a.adoc", options)])

      expect(results.first.diagnostics.size).to eq(1)
      expect(ExecutorTestCompiler.calls).to eq([["a.adoc", :instance]])
    end
  end

  describe Metanorma::Cli::Compile::PoolExecutor do
    it "converts pool hash results into Results and emits the same events" do
      errors = { "b.adoc" => ["boom"] }
      pool = RecordingPool.new(errors)
      recorder = ProgressEventRecorder.new
      executor = described_class.new(
        workers: 2, pool: pool, sealer: ->(_flavors) {},
        flavor_loader: -> {}
      )

      results = executor.compile([job("a.adoc"), job("b.adoc")],
                                 progress: recorder)

      expect(results.map(&:file)).to eq(%w[a.adoc b.adoc])
      expect(results.map(&:errors)).to eq([[], ["boom"]])
      expect(recorder.events).to eq(
        [
          [:started, "a.adoc", "pool"],
          [:done, "a.adoc", []],
          [:started, "b.adoc", "pool"],
          [:done, "b.adoc", ["boom"]],
        ],
      )
    end

    it "hands engine-spelled option hashes to the pool" do
      pool = RecordingPool.new({})
      options = Metanorma::Cli::CompileOptions.new(
        type: "iso", no_valid: true, extensions: "html",
        log_jsonl: "log.jsonl"
      )
      executor = described_class.new(
        workers: 2, pool: pool, sealer: ->(_flavors) {},
        flavor_loader: -> {}
      )

      executor.compile([job("a.adoc", options)])

      sent = pool.jobs.first[:options]
      expect(sent).to include(type: "iso", novalid: true,
                              extension_keys: [:html])
      expect(sent).not_to have_key(:no_valid)
      expect(sent).not_to have_key(:log_jsonl)
    end

    it "agrees with the sequential executor on results and event protocol" do
      errors = { "a.adoc" => [], "b.adoc" => ["boom"] }
      ExecutorTestCompiler.errors_by_file = errors
      sequential_events = ProgressEventRecorder.new
      pool_events = ProgressEventRecorder.new
      jobs = [job("a.adoc"), job("b.adoc")]

      sequential = Metanorma::Cli::Compile::SequentialExecutor.new(
        compiler: ExecutorTestCompiler,
      ).compile(jobs, progress: sequential_events)
      pooled = described_class.new(
        workers: 2, pool: RecordingPool.new(errors),
        sealer: ->(_flavors) {}, flavor_loader: -> {}
      ).compile(jobs, progress: pool_events)

      expect(pooled.map { |r| [r.file, r.errors] })
        .to eq(sequential.map { |r| [r.file, r.errors] })
      normalize = lambda do |events|
        events.map do |event|
          payload = event.first == :done ? event[2] : :worker
          [event[0], event[1], payload]
        end
      end
      expect(normalize.call(pool_events.events))
        .to eq(normalize.call(sequential_events.events))
    end
  end

  describe Metanorma::Cli::Compile::Executor do
    it "keeps a single document on the sequential executor" do
      executor = described_class.for([job("a.adoc")], workers: 4)

      expect(executor).to be_a(Metanorma::Cli::Compile::SequentialExecutor)
    end

    it "keeps zero configured workers on the sequential executor" do
      executor = described_class.for([job("a.adoc"), job("b.adoc")],
                                     workers: 0)

      expect(executor).to be_a(Metanorma::Cli::Compile::SequentialExecutor)
    end

    it "selects the pool for several documents and several workers" do
      expected =
        if Metanorma::Cli::WorkerPool.pool_capable?
          Metanorma::Cli::Compile::PoolExecutor
        else
          Metanorma::Cli::Compile::SequentialExecutor
        end

      executor = described_class.for([job("a.adoc"), job("b.adoc")],
                                     workers: 2)

      expect(executor).to be_a(expected)
    end
  end
end

# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
