# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"
require "metanorma"
require "tmpdir"
require "fileutils"
require "json"
require "precono"

# `metanorma compile --diagnostics-jsonl FILE --log-jsonl FILE`: the
# compile's Precono diagnostics and the Precono log channels' LogEvent
# records written as JSON Lines. The compile runs as a subprocess: the
# real user path, no in-process CLI or Ractor state.
RSpec.describe Metanorma::Cli::Command, "#compile" do
  describe "Precono JSONL output" do
    let(:work_dir) { File.realpath(Dir.mktmpdir("precono-jsonl-")) }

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

        本文件仅用于验证 Precono JSONL 输出。
      ADOC
    end

    def compile_doc(*args, env: {})
      run_metanorma(
        "compile", "-t", "gb", "-x", "html", "--no-install-fonts",
        "--agree-to-terms", *args,
        chdir: work_dir, env: env
      )
    end

    def json_lines(path)
      File.readlines(path).map { |line| JSON.parse(line) }
    end

    it "writes Precono diagnostics and log events for a single document" do
      doc = write_document("doc.adoc", "单文档测试")
      diag = File.join(work_dir, "diag.jsonl")
      log = File.join(work_dir, "log.jsonl")
      output, err, status = compile_doc(
        "--diagnostics-jsonl", diag, "--log-jsonl", log, doc
      )
      expect(status.success?).to be(true), output + err

      diagnostics = json_lines(diag)
      expect(diagnostics).not_to be_empty
      diagnostics.each do |record|
        expect(Precono.validate("diagnostic", record)).to be_empty
      end
      expect(diagnostics.map { |record| record["code"] }).to include("GB_1")
      expect(diagnostics.map { |record| record["source"] }.uniq)
        .to eq ["metanorma"]

      events = json_lines(log)
      expect(events).not_to be_empty
      events.each do |record|
        expect(Precono.validate("log_event", record)).to be_empty
      end
      expect(events.map { |record| record["channel"] }.uniq)
        .to include("metanorma.compile", "metanorma.cli.progress")
      phases = events
        .select { |record| record["channel"] == "metanorma.compile" }
        .map { |record| record["attributes"]["metanorma.phase"] }
      expect(phases).to include("semantic", "html", "total")
    end

    it "collects both documents' records over the Ractor worker pool" do
      unless Metanorma::Compile.const_defined?(:RactorSeal, false)
        skip "the Ractor metanorma stack is not in this bundle"
      end

      documents = [write_document("first.adoc", "池甲"),
                   write_document("second.adoc", "池乙")]
      list = write("list.txt", documents.join("\n"))
      diag = File.join(work_dir, "diag.jsonl")
      log = File.join(work_dir, "log.jsonl")
      output, err, status = compile_doc(
        "--file-list", list, "--diagnostics-jsonl", diag, "--log-jsonl", log,
        env: { "METANORMA_RACTOR_WORKERS" => "2" }
      )
      expect(status.success?).to be(true), output + err

      diagnostics = json_lines(diag)
      expect(diagnostics.size).to be >= 10 # 5 diagnostics per document
      diagnostics.each do |record|
        expect(Precono.validate("diagnostic", record)).to be_empty
      end
      expect(diagnostics.count { |record| record["code"] == "STANDOC_68" })
        .to eq 2

      events = json_lines(log)
      expect(events).not_to be_empty
      events.each do |record|
        expect(Precono.validate("log_event", record)).to be_empty
      end
      compile_events = events.select do |record|
        record["channel"] == "metanorma.compile"
      end
      sources = compile_events.map do |record|
        record["attributes"]["metanorma.source"]
      end
      expect(sources.uniq).to contain_exactly("first.adoc", "second.adoc")
    end
  end
end
# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
