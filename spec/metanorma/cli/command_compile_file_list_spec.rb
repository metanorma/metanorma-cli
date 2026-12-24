# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"
require "tmpdir"
require "fileutils"
require "open3"
require "rbconfig"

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
    exe = Metanorma::Cli.root_path.join("exe", "metanorma").to_s
    Dir.chdir(work_dir) do
      Open3.capture2e(
        { "PWD" => work_dir, "METANORMA_RACTOR_WORKERS" => workers },
        RbConfig.ruby, exe, "compile", "-t", "gb", "-x", "html",
        "--no-install-fonts", "--agree-to-terms", "--file-list", list
      )
    end
  end

  it "refuses a positional FILENAME alongside the list" do
    list = write_list("a.adoc")

    expect do
      described_class.start(["compile", "--file-list", list, "b.adoc"])
    end.to output(/not both/).to_stderr.and raise_error(SystemExit)
  end

  it "fails the run when the list declares no documents" do
    list = write_list("# an empty shard")

    expect { Metanorma::Cli.start(["compile", "--file-list", list]) }
      .to output(/lists no documents/).to_stdout
      .and raise_error(SystemExit)
  end

  it "compiles the listed documents over the Ractor worker pool" do
    unless Metanorma::Compile.const_defined?(:RactorSeal, false)
      skip "the Ractor metanorma stack is not in this bundle"
    end

    documents = [write_document("first.adoc", "文件列表甲"),
                 write_document("second.adoc", "文件列表乙")]
    output, status = compile_list(write_list(*documents))

    expect(status.success?).to be(true), output
    documents.each do |document|
      expect(File.exist?(document.sub(/\.adoc\z/, ".html"))).to be(true)
    end
  end
end
# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
