# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"

RSpec.describe Metanorma::Cli::Progress do
  let(:tty_io) do
    io = StringIO.new
    allow(io).to receive_messages(tty?: true, winsize: [40, 110])
    io
  end
  let(:pipe_io) do
    io = StringIO.new
    allow(io).to receive(:tty?).and_return(false)
    io
  end

  describe ".mode" do
    it "honours an explicit mode" do
      expect(described_class.mode(explicit: "json", io: tty_io,
                                  env: {})).to eq(:json)
    end

    it "honours METANORMA_PROGRESS over the TTY default" do
      expect(described_class.mode(io: tty_io,
                                  env: { "METANORMA_PROGRESS" => "none" }))
        .to eq(:none)
    end

    it "ignores an unknown mode and falls back to auto-detection" do
      expect(described_class.mode(io: pipe_io,
                                  env: { "METANORMA_PROGRESS" => "bogus" }))
        .to eq(:plain)
    end

    it "picks :tty on a TTY" do
      expect(described_class.mode(io: tty_io, env: {})).to eq(:tty)
    end

    it "picks :plain on a non-TTY" do
      expect(described_class.mode(io: pipe_io, env: {})).to eq(:plain)
    end

    it "picks :plain under CI" do
      expect(described_class.mode(io: tty_io, env: { "CI" => "true" }))
        .to eq(:plain)
    end

    it "picks :plain when TERM is dumb" do
      expect(described_class.mode(io: tty_io, env: { "TERM" => "dumb" }))
        .to eq(:plain)
    end
  end

  describe ".build" do
    it "builds the renderer for the mode" do
      expect(described_class.build(mode: "plain", io: pipe_io))
        .to be_a(described_class::PlainRenderer)
      expect(described_class.build(mode: "json", io: pipe_io))
        .to be_a(described_class::JsonRenderer)
      expect(described_class.build(mode: "none", io: pipe_io))
        .to be_a(described_class::NullRenderer)
      expect(described_class.build(mode: "tty", io: tty_io))
        .to be_a(described_class::TtyRenderer)
    end

    it "disables colour with NO_COLOR" do
      renderer = described_class.build(
        mode: "tty", io: tty_io, env: { "NO_COLOR" => "1" },
      )
      expect(renderer.instance_variable_get(:@palette)
        .color(:neon_pink, "x")).to eq("x")
    end
  end

  describe Metanorma::Cli::Progress::State do
    let(:files) { %w[a.adoc b.adoc c.adoc] }
    let(:state) do
      described_class.new(total: 3, workers: 2, files: files,
                          clock: -> { 100.0 })
    end

    def apply(event)
      state.apply(event)
    end

    it "starts with everything queued and zero percent" do
      snap = state.snapshot(100.0)
      expect(snap.total).to eq(3)
      expect(snap.queued).to eq(3)
      expect(snap.done).to eq(0)
      expect(snap.pct).to eq(0.0)
      expect(snap.queued_files).to eq(files)
      expect(snap.workers.map(&:status)).to eq(%i[idle idle])
    end

    it "tracks a worker slot and stage as a document runs" do
      apply([:started, "a.adoc", "worker X:0"])
      apply([:stage, "a.adoc", "semantic", :start])
      apply([:stage, "a.adoc", "semantic", :done, 2.0, true])
      apply([:stage, "a.adoc", "presentation", :start])
      snap = state.snapshot(100.0)
      slot = snap.workers.first
      expect(slot.label).to eq("w1")
      expect(slot.file).to eq("a.adoc")
      expect(slot.stage).to eq("presentation")
      expect(slot.status).to eq(:running)
      expect(snap.running).to eq(1)
      expect(snap.queued).to eq(2)
      expect(snap.pct).to be > 0
      expect(snap.pct).to be < 100
    end

    it "counts completed documents and failures" do
      apply([:started, "a.adoc", "worker X:0"])
      apply([:done, "a.adoc", []])
      apply([:started, "b.adoc", "worker X:1"])
      apply([:done, "b.adoc", ["boom"]])
      snap = state.snapshot(100.0)
      expect(snap.done).to eq(1)
      expect(snap.failed).to eq(1)
      expect(snap.pct).to be_within(0.001).of(66.667)
    end

    it "tracks the PDF lane queue" do
      apply([:started, "a.adoc", "worker X:0"])
      apply([:stage, "a.adoc", "pdf", :start])
      apply([:started, "b.adoc", "worker X:1"])
      apply([:stage, "b.adoc", "pdf", :start])
      apply([:pdf_start, "/tmp/a.pdf"])
      snap = state.snapshot(100.0)
      expect(snap.pdf.current).to eq("/tmp/a.pdf")
      expect(snap.pdf.queue).to eq(1)
    end
  end

  describe Metanorma::Cli::Progress::Layout do
    let(:glyphs) { Metanorma::Cli::Progress::Glyphs.for(env: {}) }
    let(:palette) { Metanorma::Cli::Progress::Palette.new(depth: :none) }
    let(:layout) do
      described_class.new(glyphs: glyphs, palette: palette, width: 110)
    end

    it "renders the overall bar, metrics, worker rows and PDF lane" do
      state = Metanorma::Cli::Progress::State.new(
        total: 2, workers: 2, files: %w[a.adoc b.adoc],
      )
      state.apply([:started, "a.adoc", "worker X:0"])
      state.apply([:stage, "a.adoc", "semantic", :start])
      state.apply([:started, "b.adoc", "worker X:1"])
      state.apply([:stage, "b.adoc", "pdf", :start])
      state.apply([:pdf_start, "/tmp/b.pdf"])
      lines = layout.render(state.snapshot, spin: 1).join("\n")
      expect(lines).to include("metanorma compile")
      expect(lines).to include("2 documents")
      expect(lines).to include("2 workers")
      expect(lines).to include("w1")
      expect(lines).to include("a.adoc")
      expect(lines).to include("semantic")
      expect(lines).to include("b.pdf")
    end

    it "lists failures with their artifact paths in the summary" do
      summary = {
        results: [{ file: "a.adoc", errors: [] },
                  { file: "b.adoc", errors: ["boom", "bang"] }],
        elapsed: 78.0, workers: 2,
        artifacts: { "b.adoc" => [
          ["diagnostics", "/out/b.diagnostics.json"],
          ["log", "/src/b.asciidoc.log.txt"],
        ] }
      }
      lines = layout.summary_lines(summary).join("\n")
      expect(lines).to include("1 of 2 documents compiled")
      expect(lines).to include("b.adoc — 2 errors")
      expect(lines).to include("/out/b.diagnostics.json")
      expect(lines).to include("/src/b.asciidoc.log.txt")
    end

    it "truncates long document names in the worker row" do
      long = "#{'a' * 200}.adoc"
      state = Metanorma::Cli::Progress::State.new(
        total: 1, workers: 1, files: [long],
      )
      state.apply([:started, long, "worker X:0"])
      state.apply([:stage, long, "semantic", :start])
      line = layout.render(state.snapshot).find { |l| l.include?("w1") }
      expect(line).to include("…")
      expect(line).not_to include(long)
    end
  end

  describe Metanorma::Cli::Progress::PlainRenderer do
    let(:io) { StringIO.new }
    let(:glyphs) { Metanorma::Cli::Progress::Glyphs.for(env: {}) }
    let(:renderer) { described_class.new(io: io, glyphs: glyphs) }

    it "prints one line per completed document, logs, and a summary" do
      renderer.start(total: 2, workers: 2, files: %w[a.adoc b.adoc])
      renderer.record([:started, "a.adoc", "w0"])
      renderer.record([:done, "a.adoc", []])
      renderer.record([:started, "b.adoc", "w1"])
      renderer.log("b.adoc", "WARN", "watch out")
      renderer.record([:done, "b.adoc", ["boom"]])
      renderer.finish(results: [
                        { file: "a.adoc", errors: [] },
                        { file: "b.adoc", errors: ["boom"] },
                      ], elapsed: 12.0, workers: 2, artifacts: {})
      out = io.string
      expect(out).to include("[1/2  50%]")
      expect(out).to include("a.adoc")
      expect(out).to include("[warn] b.adoc: watch out")
      expect(out).to include("b.adoc (")
      expect(out).to include("1 failed")
    end
  end

  describe Metanorma::Cli::Progress::JsonRenderer do
    it "emits NDJSON events" do
      io = StringIO.new
      renderer = described_class.new(io: io)
      renderer.start(total: 1, workers: 1, files: ["a.adoc"])
      renderer.record([:done, "a.adoc", []])
      renderer.log("a.adoc", "INFO", "hello")
      renderer.finish(results: [{ file: "a.adoc", errors: [] }],
                      elapsed: 1.0, workers: 1, artifacts: {})
      events = io.string.lines.map { |line| JSON.parse(line)["event"] }
      expect(events).to eq(%w[start done log summary])
    end
  end

  describe Metanorma::Cli::Progress::Glyphs do
    it "uses the synthwave emoji set for UTF-8 locales" do
      glyphs = described_class.for(env: { "LANG" => "en_US.UTF-8" })
      expect(glyphs[:success]).to eq("✅")
      expect(glyphs.stage("semantic")).to eq("🧬")
    end

    it "falls back to ASCII with METANORMA_ASCII" do
      glyphs = described_class.for(env: { "METANORMA_ASCII" => "1" })
      expect(glyphs[:success]).to eq("OK")
    end

    it "counts emoji as two cells" do
      expect(described_class.cells("✅")).to eq(2)
      expect(described_class.cells("ab")).to eq(2)
    end
  end
end
# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
