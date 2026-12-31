# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations

require "spec_helper"

RSpec.describe Metanorma::Cli::CompileOptions do
  let(:dir) { Dir.mktmpdir("compile-options-") }

  after { FileUtils.rmtree(dir) }

  describe "#to_engine_options" do
    it "drops the CLI-only keys" do
      options = described_class.new(
        type: "iso", file_list: "list.txt", version: true,
        log_messages: true, diagnostics_jsonl: "d.jsonl",
        log_jsonl: "l.jsonl", log_level: "debug"
      )

      engine = options.to_engine_options

      expect(engine.keys.sort).to eq(%i[base_dir extract_type type])
    end

    it "maps the CLI no_valid switch to the engine novalid option" do
      options = described_class.new(type: "iso", no_valid: true)

      engine = options.to_engine_options

      expect(engine).to include(novalid: true)
      expect(engine).not_to have_key(:no_valid)
    end

    it "normalizes extract and extensions" do
      options = described_class.new(
        type: "iso", extract: "extract, sourcecode",
        extensions: "html, rxl"
      )

      engine = options.to_engine_options

      expect(engine[:extract]).to eq("extract")
      expect(engine[:extract_type]).to eq(%i[extract sourcecode])
      expect(engine[:extension_keys]).to eq(%i[html rxl])
      expect(engine).not_to have_key(:extensions)
    end

    it "defaults extract_type to an empty list" do
      engine = described_class.new(type: "iso").to_engine_options

      expect(engine[:extract_type]).to eq([])
      expect(engine).not_to have_key(:extract)
    end

    it "wraps require in an array and keeps arrays as given" do
      expect(described_class.new(require: "lib").to_engine_options[:require])
        .to eq(["lib"])
      expect(described_class.new(require: %w[a b]).to_engine_options[:require])
        .to eq(%w[a b])
    end

    it "defaults base_dir to the working directory" do
      engine = described_class.new(type: "iso").to_engine_options

      expect(engine[:base_dir]).to eq(Dir.pwd)
    end

    it "keeps an explicit base_dir" do
      engine = described_class.new(base_dir: dir).to_engine_options

      expect(engine[:base_dir]).to eq(dir)
    end

    it "omits nil values" do
      engine = described_class.new(type: "iso", output_dir: nil,
                                   format: :asciidoc).to_engine_options

      expect(engine).to include(type: "iso", format: :asciidoc)
      expect(engine).not_to have_key(:output_dir)
    end

    it "is idempotent over already normalized engine options" do
      engine = described_class.new(
        type: "iso", no_valid: true, extensions: "html,rxl",
        extract: "extract,sourcecode"
      ).to_engine_options

      again = described_class.new(engine).to_engine_options

      expect(again).to eq(engine)
    end
  end

  describe "#to_override_options" do
    it "selects the compile subset in the engine spelling" do
      options = described_class.new(
        type: "iso", format: :asciidoc, install_fonts: true,
        no_valid: false, continue_without_fonts: true, strict: true,
        progress: false, extensions: "rxl", output_dir: "out"
      )

      expect(options.to_override_options).to eq(
        install_fonts: true, novalid: false,
        continue_without_fonts: true, strict: true, progress: false,
        extensions: "rxl"
      )
    end

    it "keeps the raw extensions value for the site/collection lanes" do
      options = described_class.new(extensions: "html,rxl")

      expect(options.to_override_options).to eq(extensions: "html,rxl")
    end
  end

  describe "typed readers" do
    it "reads no_valid from either spelling" do
      expect(described_class.new(no_valid: true).no_valid?).to be(true)
      expect(described_class.new(novalid: true).no_valid?).to be(true)
      expect(described_class.new(no_valid: false).no_valid?).to be(false)
      expect(described_class.new({}).no_valid?).to be(false)
    end

    it "reads the jsonl paths and log level" do
      options = described_class.new(
        diagnostics_jsonl: " diag.jsonl ", log_jsonl: "log.jsonl",
        log_level: "DEBUG"
      )

      expect(options.diagnostics_jsonl).to eq("diag.jsonl")
      expect(options.log_jsonl).to eq("log.jsonl")
      expect(options.log_level).to eq("debug")
      expect(options).to be_diagnostics
      expect(options).to be_log
    end

    it "defaults the log level to info" do
      expect(described_class.new({}).log_level).to eq("info")
      expect(described_class.new({}).diagnostics_jsonl).to be_nil
    end

    it "normalizes warning to warn" do
      expect(described_class.new(log_level: "warning").log_level)
        .to eq("warn")
    end

    it "rejects an unknown log level" do
      expect { described_class.new(log_level: "loud") }
        .to raise_error(Metanorma::Cli::Errors::InvalidArgumentsError,
                        /Unknown --log-level/)
    end

    it "normalizes the extensions list" do
      expect(described_class.new(extensions: "html, rxl").extensions)
        .to eq(%w[html rxl])
      expect(described_class.new({}).extensions).to eq([])
    end
  end

  describe "value semantics" do
    it "is immutable and merge/except return new values" do
      options = described_class.new(type: "iso")
      merged = options.merge(no_valid: true)
      dropped = merged.except(:no_valid)

      expect(options).to be_frozen
      expect(merged[:no_valid]).to be(true)
      expect(options[:no_valid]).to be_nil
      expect(dropped.key?(:no_valid)).to be(false)
    end
  end
end

# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
