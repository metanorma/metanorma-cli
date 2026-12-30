# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"
require "tmpdir"
require "json"
require "precono"

RSpec.describe Metanorma::Cli::Compile::Runner do
  let(:dir) { Dir.mktmpdir("compile-runner-") }
  let(:calls) { [] }

  after { FileUtils.rmtree(dir) }

  def compiler_class(errors: [], diagnostics: [])
    captured = calls
    Class.new do
      define_singleton_method(:compile) do |file, options|
        captured << [file, options]
        errors
      end
      define_singleton_method(:compile_with_diagnostics) do |file, options|
        captured << [file, options]
        [errors, diagnostics]
      end
    end
  end

  def diagnostic
    Precono::Diagnostic.new(
      code: "GB_1", severity: "warning", message: "a warning",
      source: "metanorma"
    )
  end

  describe ".jobs_for" do
    it "builds one Job per document carrying the resolved CLI options" do
      options = Metanorma::Cli::CompileOptions.from(type: "gb",
                                                    no_valid: true)
      jobs = described_class.jobs_for(%w[a.adoc b.adoc], options)

      expect(jobs.map(&:file)).to eq(["a.adoc", "b.adoc"])
      expect(jobs.first.options[:type]).to eq("gb")
      expect(jobs.first.options[:no_valid]).to be(true)
    end
  end

  describe "#compile_documents" do
    it "raises the combined CompilationError when a document fails" do
      runner = described_class.new(workers: 0,
                                   compiler_class: compiler_class(
                                     errors: ["boom"],
                                   ))

      expect { runner.compile_documents(["a.adoc"], type: "gb") }
        .to raise_error(Metanorma::Cli::Errors::CompilationError,
                        /boom/)
    end

    it "hands the run diagnostics to the Precono output in order" do
      diag_path = File.join(dir, "diag.jsonl")
      precono = Metanorma::Cli::PreconoOutput.new(
        diagnostics_jsonl: diag_path,
      )
      precono.start
      runner = described_class.new(
        workers: 0, precono_output: precono,
        compiler_class: compiler_class(diagnostics: [diagnostic])
      )
      runner.compile_documents(%w[a.adoc b.adoc], type: "gb")
      precono.finish

      codes = File.readlines(diag_path).map do |line|
        JSON.parse(line)["code"]
      end
      expect(codes).to eq(%w[GB_1 GB_1])
    end
  end

  describe Metanorma::Cli::Compile::Executor do
    it "uses the sequential executor for a single document" do
      expect(described_class.for(1, workers: 2))
        .to be_a(Metanorma::Cli::Compile::SequentialExecutor)
    end

    it "uses the sequential executor when the pool is disabled" do
      expect(described_class.for(3, workers: 0))
        .to be_a(Metanorma::Cli::Compile::SequentialExecutor)
    end

    it "uses the pool executor for several documents with workers" do
      stub_const("Fractor::RUBY_4_0_OR_HIGHER", true)
      stub_const("RUBY_PLATFORM", "x86_64-linux")

      expect(described_class.for(2, workers: 2))
        .to be_a(Metanorma::Cli::Compile::PoolExecutor)
    end
  end
end
# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
