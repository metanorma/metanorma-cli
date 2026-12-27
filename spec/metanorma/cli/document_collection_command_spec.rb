# frozen_string_literal: true

require "spec_helper"
require "metanorma/document"

RSpec.describe Metanorma::Cli, "document collection routing" do
  it "routes `metanorma collection validate|plan|build` to the document " \
     "collection pipeline" do
    allow(Metanorma::Document::CLI).to receive(:run).and_return(0)

    expect do
      Metanorma::Cli.start(
        ["collection", "validate", "--config", "rendering.yml"],
      )
    end.to raise_error(SystemExit) { |e| expect(e.status).to eq 0 }

    expect(Metanorma::Document::CLI).to have_received(:run)
      .with(["collection", "validate", "--config", "rendering.yml"])
  end

  it "keeps the legacy manifest form on `metanorma collection FILENAME`" do
    expect(Metanorma::Cli.document_collection_command?(
             %w(collection metanorma.yml),
           )).to be false
    expect(Metanorma::Cli.document_collection_command?(%w(collection build)))
      .to be true
  end
end
