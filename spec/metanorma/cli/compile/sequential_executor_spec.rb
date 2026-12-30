# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"

RSpec.describe Metanorma::Cli::Compile::SequentialExecutor do
  let!(:events) { events_collector }
  let(:calls) { [] }

  after { Metanorma::Log.reset! }

  # A minimal compiler implementation behind the executor's compiler seam.
  def compiler_class(errors: [], diagnostics: [], raise_error: nil)
    captured = calls
    Class.new do
      define_singleton_method(:compile) do |file, options|
        captured << [file, options]
        raise raise_error if raise_error

        errors
      end
      define_singleton_method(:compile_with_diagnostics) do |file, options|
        captured << [file, options]
        raise raise_error if raise_error

        [errors, diagnostics]
      end
    end
  end

  def events_collector
    collected = []
    Metanorma::Log.configure { |c| c.sink = ->(event) { collected << event } }
    collected
  end

  def job(file)
    Metanorma::Cli::Compile::Job.new(file: file, options: { type: "gb" })
  end

  it "compiles every job in order and returns one Result each" do
    executor = described_class.new(compiler_class: compiler_class,
                                   env: {})
    results = executor.compile([job("a.adoc"), job("b.adoc")])

    expect(calls.map(&:first)).to eq(["a.adoc", "b.adoc"])
    expect(results.map(&:file)).to eq(["a.adoc", "b.adoc"])
    expect(results.map(&:errors)).to eq([[], []])
  end

  it "emits the pool's progress lines when METANORMA_PROGRESS is set" do
    executor = described_class.new(
      compiler_class: compiler_class,
      env: { "METANORMA_PROGRESS" => "plain" },
    )
    executor.compile([job("a.adoc"), job("b.adoc")])

    messages = events.map(&:message)
    expect(events.map(&:channel).uniq).to eq(["metanorma_cli.progress"])
    first = messages.find { |m| m.include?("a.adoc") }
    second = messages.find { |m| m.include?("b.adoc") }
    expect(first).to match(/\A\[1\/2\s+50%\]/)
    expect(second).to match(/\A\[2\/2 100%\]/)
    expect(messages).to include(a_string_matching(/documents compiled/))
  end

  it "emits no progress events without an explicit progress mode" do
    executor = described_class.new(compiler_class: compiler_class, env: {})
    executor.compile([job("a.adoc")])

    expect(events).to be_empty
  end

  it "returns the compiler errors as Result data" do
    executor = described_class.new(
      compiler_class: compiler_class(errors: ["boom"]), env: {},
    )
    results = executor.compile([job("a.adoc")])

    expect(results.first.errors).to eq(["boom"])
    expect(results.first).to be_failed
  end

  it "collects diagnostics through the diagnostics compiler entry point" do
    diagnostic = Struct.new(:name).new("GB_1")
    executor = described_class.new(
      compiler_class: compiler_class(diagnostics: [diagnostic]),
      env: {}, diagnostics: true
    )
    results = executor.compile([job("a.adoc")])

    expect(results.first.diagnostics).to eq([diagnostic])
  end

  it "turns a raised CompilationError into a failed Result" do
    error = Metanorma::Cli::Errors::CompilationError.new(["bad"])
    executor = described_class.new(
      compiler_class: compiler_class(raise_error: error), env: {},
    )
    results = executor.compile([job("a.adoc")])

    expect(results.first.errors).to eq(["bad"])
  end
end
# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
