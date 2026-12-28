# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"
require "tmpdir"
require "fileutils"
require "stringio"

# Memoizes the two STS reverse conversions (the typed STS and Metanorma
# document models build their lutaml classes once per process) so each
# runs once for the spec file.
module StsConvertSpecData
  FIXTURE = File.expand_path("../../assets/sample_sts.xml", __dir__).freeze

  class << self
    def converted(format)
      @converted ||= {}
      @converted[format] ||= convert_to_string(format)
    end

    private

    def convert_to_string(format)
      Dir.mktmpdir("convert-sts-") do |dir|
        out = File.join(dir, "converted.#{format}")
        run_convert(FIXTURE, "--input-format", "sts",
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

# `metanorma convert` for NISO/ISO STS XML input rides the model-driven
# STS reverse transformer in metanorma (Metanorma::Document::Sts.reverse).
RSpec.describe Metanorma::Cli::Command, "#convert" do
  let(:fixture) { StsConvertSpecData::FIXTURE }
  let(:work_dir) { Dir.mktmpdir("convert-sts-") }

  after { FileUtils.remove_entry(work_dir) }

  def run_convert(*args)
    capture_stdout { Metanorma::Cli.start(["convert", *args]) }
  end

  it "writes Metanorma XML for --output_format xml" do
    xml = StsConvertSpecData.converted("xml")

    expect(xml).to include("<metanorma")
    expect(xml).to include("<bibdata")
    expect(xml).to include("Widget Specification")
    expect(xml).to include("This document covers")
    expect(xml).to include("<sections")
  end

  it "writes AsciiDoc for --output_format adoc" do
    adoc = StsConvertSpecData.converted("adoc")

    expect(adoc).to start_with("= ")
    expect(adoc).to include("Widget Specification")
    expect(adoc).to include("This document covers")
    expect(adoc).to include("== Scope")
  end

  it "defaults to XML, detects STS input, and keeps the input file" do
    copy = File.join(work_dir, "draft.xml")
    FileUtils.cp(fixture, copy)

    run_convert(copy)

    xml = File.read(File.join(work_dir, "draft.metanorma.xml"))
    expect(xml).to include("<metanorma")
    expect(File.read(copy)).to include("<standard")
  end

  it "uses the default output name for AsciiDoc" do
    copy = File.join(work_dir, "draft.sts.xml")
    FileUtils.cp(fixture, copy)

    run_convert(copy, "--input-format", "sts", "--output-format", "adoc")

    expect(File).to exist(File.join(work_dir, "draft.sts.adoc"))
  end

  it "rejects an unsupported output format for STS input" do
    out = File.join(work_dir, "converted.iso")
    output = run_convert(fixture, "--input-format", "sts",
                         "--output-format", "iso", "--output-file", out)

    expect(output).to include("Unsupported output format for STS input")
    expect(File).not_to exist(out)
  end

  it "rejects the retired XSLT-only options" do
    out = File.join(work_dir, "converted.xml")
    output = run_convert(fixture, "--input-format", "sts",
                         "--xsl-file", "custom.xsl", "--output-file", out)

    expect(output).to include("Unsupported option(s) for STS input")
    expect(output).to include("--xsl_file")
    expect(File).not_to exist(out)
  end
end
# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
