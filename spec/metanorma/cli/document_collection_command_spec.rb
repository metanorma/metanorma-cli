# frozen_string_literal: true

require "spec_helper"
require "metanorma/document"

RSpec.describe Metanorma::Cli::Command, "collection" do
  before do
    allow(Metanorma::Document::CLI).to receive(:run).and_return(0)
  end

  {
    "validate" => ["--config", "rendering.yml", "--source-root", "iso=/tmp/iso",
                   "--source-root", "iho=/tmp/iho", "--compile"],
    "plan" => ["--config", "rendering.yml", "--output", "site",
               "--kind", "site-spa"],
    "build" => ["--config", "rendering.yml", "--kind", "site-spa",
                "--destination-root", "_site", "--report", "report.json"],
  }.each do |action, options|
    it "routes `metanorma collection #{action}` to the document CLI" do
      argv = ["collection", action, *options]

      Metanorma::Cli.start(argv)

      expect(Metanorma::Document::CLI).to have_received(:run).with(argv)
    end
  end

  it "exits with the document CLI status when the run fails" do
    allow(Metanorma::Document::CLI).to receive(:run).and_return(1)

    expect do
      Metanorma::Cli.start(["collection", "validate", "--config", "r.yml"])
    end.to raise_error(SystemExit) { |e| expect(e.status).to eq(1) }
  end

  it "shows the document collection usage for `collection <action> --help`" do
    Metanorma::Cli.start(["collection", "validate", "--help"])

    expect(Metanorma::Document::CLI).to have_received(:run)
      .with(["collection", "--help"])
  end

  it "keeps the legacy manifest renderer for `metanorma collection FILE`" do
    allow(Metanorma::Cli::Collection).to receive(:render)

    Metanorma::Cli.start(["collection", "collection.yml"])

    expect(Metanorma::Cli::Collection).to have_received(:render)
      .with("collection.yml", anything)
    expect(Metanorma::Document::CLI).not_to have_received(:run)
  end
end
