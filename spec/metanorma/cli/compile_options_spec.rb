# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"

RSpec.describe Metanorma::Cli::CompileOptions do
  it "translates the CLI spellings to the engine's option names" do
    options = described_class.from(
      type: "gb", no_valid: true, extensions: "html, pdf", extract: "xml,json",
      require: "foo", file_list: "list.txt", version: true, log_jsonl: "l",
      diagnostics_jsonl: "d", log_level: "debug"
    )

    expect(options.to_engine_options).to eq(
      type: "gb",
      novalid: true,
      extract_type: %i[xml json],
      extract: "xml",
      extension_keys: %i[html pdf],
      require: ["foo"],
      base_dir: Dir.pwd,
    )
  end

  it "drops nil values and CLI-only switches from the engine options" do
    options = described_class.from(type: "iso", agree_to_terms: nil,
                                   log_messages: true)

    expect(options.to_engine_options.keys)
      .to contain_exactly(:type, :extract_type, :base_dir)
  end

  it "keeps an explicit base_dir over the working directory default" do
    options = described_class.from(base_dir: "/tmp/base")

    expect(options.to_engine_options[:base_dir]).to eq("/tmp/base")
  end

  it "keeps an engine-spelled novalid untouched" do
    options = described_class.from(novalid: true)

    expect(options.no_valid?).to be(true)
    expect(options.to_engine_options[:novalid]).to be(true)
  end

  it "answers the CLI-only readers" do
    options = described_class.from(
      no_valid: true, version: true, log_messages: true,
      file_list: "f.txt", diagnostics_jsonl: "d.jsonl",
      log_jsonl: "l.jsonl", log_level: "warn"
    )

    expect(options.no_valid?).to be(true)
    expect(options.version?).to be(true)
    expect(options.log_messages?).to be(true)
    expect(options.file_list).to eq("f.txt")
    expect(options.diagnostics_jsonl).to eq("d.jsonl")
    expect(options.log_jsonl).to eq("l.jsonl")
    expect(options.log_level).to eq("warn")
  end

  it "extracts the compile subset of a wider command's options" do
    options = described_class.extract(
      output_dir: "site", config: "metanorma.yml", strict: true,
      no_valid: true, extensions: "html"
    )

    expect(options.to_override_options).to eq(
      strict: true, novalid: true, extensions: "html",
    )
  end
end
# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
