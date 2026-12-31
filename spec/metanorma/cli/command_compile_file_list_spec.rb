# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"
require "metanorma"
require "tmpdir"
require "fileutils"

# `metanorma compile --file-list PATH`: the listed documents are the whole
# corpus of the run, so one shard of a large corpus names its own documents
# instead of leaning on a glob. The compile itself runs as a subprocess:
# the real user path, no in-process CLI or Ractor state.
RSpec.describe Metanorma::Cli::Command, "#compile" do
  let(:work_dir) { File.realpath(Dir.mktmpdir("file-list-")) }

  after { FileUtils.rmtree(work_dir) }

  def write(name, contents)
    path = File.join(work_dir, name)
    File.write(path, contents)
    path
  end

  def write_document(name, title)
    write(name, <<~ADOC)
      = #{title}
      :docfile: #{name}
      :nodoc:
      :novalid:
      :no-isobib:
      :mn-document-class: gb
      :mn-output-extensions: html
      :language: zh

      == 范围

      本文件仅用于验证文件列表编译。
    ADOC
  end

  def write_list(*documents)
    write("shard.txt", documents.join("\n"))
  end

  def compile_list(list, workers: "2")
    run_metanorma(
      "compile", "-t", "gb", "-x", "html", "--no-install-fonts",
      "--agree-to-terms", "--file-list", list,
      chdir: work_dir,
      env: { "METANORMA_RACTOR_WORKERS" => workers }
    )
  end

  it "refuses a positional FILENAME alongside the list" do
    list = write_list("a.adoc")

    out, err, status = run_cli("compile", "--file-list", list, "b.adoc")

    expect(status).to eq(1)
    expect(out).to eq("")
    expect(err).to include("not both")
  end

  it "fails the run when the list declares no documents" do
    list = write_list("# an empty shard")

    out, err, status = run_cli("compile", "--file-list", list)

    expect(status).to eq(1)
    expect(err).to eq("")
    expect(out).to include("lists no documents")
  end

  it "compiles the listed documents over the Ractor worker pool" do
    unless Metanorma::Compile.const_defined?(:RactorSeal, false)
      skip "the Ractor metanorma stack is not in this bundle"
    end

    documents = [write_document("first.adoc", "文件列表甲"),
                 write_document("second.adoc", "文件列表乙")]
    output, err, status = compile_list(write_list(*documents))

    expect(status.success?).to be(true), output + err
    documents.each do |document|
      expect(File.exist?(document.sub(/\.adoc\z/, ".html"))).to be(true)
    end
  end

  # The worker Ractors compile a flavor whose namespace autoloads lazily
  # (Metanorma::Gb::CitationStyle, reached by the GB presentation
  # stage): the autoload must be resolved in the main Ractor before the
  # pool spawns, or the worker raises Ractor::IsolationError on Ruby 4.1
  # (metanorma#2083).
  it "seals the compiled flavor's autoloads before the pool spawns" do
    unless Metanorma::Compile.const_defined?(:RactorSeal, false)
      skip "the Ractor metanorma stack is not in this bundle"
    end

    documents = [write_document("seal-first.adoc", "文件列表甲"),
                 write_document("seal-second.adoc", "文件列表乙")]
    output, err, status = compile_list(write_list(*documents))

    expect(status.success?).to be(true), output + err
    expect(output + err).not_to include("Ractor::IsolationError")
  end
end
# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
