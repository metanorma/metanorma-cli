# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"
require "tmpdir"
require "fileutils"

# `metanorma convert` for RFC XML v3 input rides the model-driven
# transformer in metanorma-ietf; STS and Metanorma input are covered
# by their own converter specs.
RSpec.describe Metanorma::Cli::Command, "#convert" do
  let(:fixture) do
    File.expand_path("../../assets/rfc_v3_minimal.xml", __dir__)
  end
  let(:work_dir) { Dir.mktmpdir("convert-rfc-") }

  after { FileUtils.remove_entry(work_dir) }

  def run_convert(*args)
    out, err, status = run_cli("convert", *args)
    expect(status).to eq(0), err
    expect(err).to eq("")
    out
  end

  it "writes Metanorma XML for --output_format xml" do
    out = File.join(work_dir, "converted.xml")
    run_convert(fixture, "--input-format", "rfc",
                "--output-format", "xml", "--output-file", out)

    xml = File.read(out)
    expect(xml).to include("<metanorma")
    expect(xml).to include("<bibdata")
    expect(xml).to include("Example Document")
    expect(xml).to include("Hello world.")
  end

  it "defaults to Metanorma XML without overwriting the input" do
    copy = File.join(work_dir, "draft.xml")
    FileUtils.cp(fixture, copy)

    run_convert(copy, "--input-format", "rfc")

    xml = File.read(File.join(work_dir, "draft.metanorma.xml"))
    expect(xml).to include("<metanorma")
    expect(File.read(copy)).to include("<rfc")
  end

  it "writes AsciiDoc for --output_format adoc" do
    out = File.join(work_dir, "converted.adoc")
    run_convert(fixture, "--input-format", "rfc",
                "--output-format", "adoc", "--output-file", out)

    adoc = File.read(out)
    expect(adoc).to start_with("= ")
    expect(adoc).to include("Example Document")
    expect(adoc).to include("Hello world.")
  end

  it "uses the default output name for AsciiDoc" do
    copy = File.join(work_dir, "draft.xml")
    FileUtils.cp(fixture, copy)

    run_convert(copy, "--input-format", "rfc", "--output-format", "adoc")

    expect(File).to exist(File.join(work_dir, "draft.adoc"))
  end

  it "rejects an unsupported output format for RFC input" do
    out = File.join(work_dir, "converted.iso")
    output = run_convert(fixture, "--input-format", "rfc",
                         "--output-format", "iso", "--output-file", out)

    expect(output).to include("Unsupported output format for RFC input")
    expect(File).not_to exist(out)
  end

  it "detects RFC input from the root element without --input-format" do
    out = File.join(work_dir, "converted.xml")
    run_convert(fixture, "--output-format", "xml", "--output-file", out)

    xml = File.read(out)
    expect(xml).to include("<metanorma")
    expect(xml).to include("Example Document")
  end

  it "rejects a root element that matches no converter" do
    source = File.join(work_dir, "unknown.xml")
    File.write(source, "<unknown-root/>")
    out = File.join(work_dir, "converted.xml")
    output = run_convert(source, "--output-format", "xml", "--output-file", out)

    expect(output).to include("Cannot detect the input format of #{source}")
    expect(output).to include("root element: unknown-root")
    expect(File).not_to exist(out)
  end
end
# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
