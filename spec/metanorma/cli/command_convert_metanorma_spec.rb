# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"
require "tmpdir"
require "fileutils"
require "stringio"

# Memoizes the forward STS conversions (the flavor document model and
# the STS engine build their lutaml classes once per process).
module MetanormaConvertSpecData
  FIXTURE = File.expand_path(
    "../../assets/metanorma_minimal.xml", __dir__
  ).freeze

  class << self
    def converted(format)
      @converted ||= {}
      @converted[format] ||= convert_to_string(format)
    end

    private

    def convert_to_string(format)
      Dir.mktmpdir("convert-mn-") do |dir|
        out = File.join(dir, "converted.#{format}")
        run_convert(FIXTURE, "--input-format", "metanorma",
                    "--output-format", format, "--output-file", out)
        File.read(out)
      end
    end

    def run_convert(fixture, *args)
      original = $stdout
      $stdout = StringIO.new
      Metanorma::Cli.start(["convert", fixture, *args])
    ensure
      $stdout = original
    end
  end
end

# `metanorma convert --input_format metanorma` rides the model-driven
# forward STS transformers (Metanorma::Document::Sts for NISO,
# Metanorma::Iso::Sts for ISO) and the Adoc writer.
RSpec.describe Metanorma::Cli::Command, "#convert" do
  let(:fixture) { MetanormaConvertSpecData::FIXTURE }
  let(:work_dir) { Dir.mktmpdir("convert-mn-") }

  after { FileUtils.remove_entry(work_dir) }

  def run_convert(*args)
    capture_stdout { Metanorma::Cli.start(["convert", *args]) }
  end

  it "writes NISO STS XML for --output_format niso" do
    xml = MetanormaConvertSpecData.converted("niso")

    expect(xml).to include("<standard")
    expect(xml).to include("<std-meta>")
    expect(xml).to include("Round Trip Sample")
    expect(xml).to include("<sec")
  end

  it "writes ISO STS XML for --output_format iso" do
    xml = MetanormaConvertSpecData.converted("iso")

    expect(xml).to include("<standard")
    expect(xml).to include("<processing-meta")
    expect(xml).to include("Round Trip Sample")
  end

  it "writes AsciiDoc for --output_format adoc" do
    adoc = MetanormaConvertSpecData.converted("adoc")

    expect(adoc).to start_with("= Round Trip Sample")
    expect(adoc).to include("== Scope")
    expect(adoc).to include("Widgets,")
  end

  it "passes the Metanorma XML through for --output_format xml" do
    xml = MetanormaConvertSpecData.converted("xml")

    expect(xml).to eq(File.read(fixture))
  end

  it "defaults to NISO STS, detecting metanorma input, without overwriting" do
    copy = File.join(work_dir, "draft.xml")
    FileUtils.cp(fixture, copy)

    run_convert(copy)

    xml = File.read(File.join(work_dir, "draft.metanorma.xml"))
    expect(xml).to include("<standard")
    expect(File.read(copy)).to include("<metanorma")
  end

  it "rejects an unknown input format" do
    out = File.join(work_dir, "converted.xml")
    output = run_convert(fixture, "--input-format", "unknown",
                         "--output-file", out)

    expect(output).to include("Unknown input format: unknown")
    expect(File).not_to exist(out)
  end

  it "rejects an unsupported output format for Metanorma input" do
    out = File.join(work_dir, "converted.rfc")
    output = run_convert(fixture, "--input-format", "metanorma",
                         "--output-format", "rfc", "--output-file", out)

    expect(output).to include("Unsupported output format for Metanorma input")
    expect(File).not_to exist(out)
  end

  it "rejects the retired XSLT-only options" do
    out = File.join(work_dir, "converted.xml")
    output = run_convert(fixture, "--input-format", "metanorma",
                         "--semantic", "--output-file", out)

    expect(output).to include("Unsupported option(s) for Metanorma input")
    expect(output).to include("--semantic")
    expect(File).not_to exist(out)
  end
end
# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
