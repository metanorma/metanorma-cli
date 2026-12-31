# frozen_string_literal: true

require "spec_helper"
require "metanorma"
require "metanorma-core"

begin
  require "metanorma-iala"
rescue LoadError
  # metanorma-iala is an optional direct-flavor gem
end

# THE integration gate of the flavor/taste restructure: identity comes
# from the core table, direct flavors register their own entries and
# processor backends, renderers resolve through the table, and a real
# ISO presentation-XML document renders through the resolved renderer.
RSpec.describe "flavor table integration" do
  before do
    require "metanorma/iso/document"
    require "metanorma-oiml"
    require "metanorma-pdfa"
    require "metanorma-taste"
    # the taste register retries core-table registration on the aliases
    # boot step; find(:icc) alone does not trigger it
    Metanorma::TasteRegister.instance.aliases
  end

  it "resolves ISO canonically and chains the ICC taste" do
    entry = Metanorma::Core::Flavors.find(:iso)
    expect(entry).not_to be_nil
    expect(entry.base_flavor).to be_nil

    icc = Metanorma::Core::Flavors.find(:icc)
    expect(icc&.base_flavor).to eq(:iso)
    expect(Metanorma::Core::Flavors.table.canonical(:icc).name).to eq(:iso)
  end

  # The core renamed the processor reader from asciidoctor_backend to
  # converter_backend (metanorma ebd26947c); read either so this spec runs
  # against both the released core and the renamed one.
  def converter_backend(processor_class)
    processor = processor_class.new
    if processor.respond_to?(:converter_backend)
      return processor.converter_backend
    end

    processor.asciidoctor_backend
  end

  it "registers direct flavors with their processors and converter backends" do
    oiml = Metanorma::Core::Flavors.find(:oiml)
    expect(oiml).not_to be_nil
    expect(oiml.base_flavor).to be_nil
    expect(oiml.processor).to eq(Metanorma::Oiml::Processor)
    expect(converter_backend(oiml.processor)).to eq(:iso)

    pdfa = Metanorma::Core::Flavors.find(:pdfa)
    expect(pdfa).not_to be_nil
    expect(pdfa.base_flavor).to be_nil
    expect(pdfa.processor).to eq(Metanorma::Pdfa::Processor)
    expect(converter_backend(pdfa.processor)).to eq(:ribose)
  end

  it "registers the IALA direct flavor over the IHO converter backend" do
    unless defined?(Metanorma::Iala::Processor)
      skip "metanorma-iala is not installed"
    end

    iala = Metanorma::Core::Flavors.find(:iala)
    expect(iala).not_to be_nil
    expect(iala.base_flavor).to be_nil
    expect(iala.processor).to eq(Metanorma::Iala::Processor)
    expect(converter_backend(iala.processor)).to eq(:iho)
  end

  it "renders an ISO document through the table-resolved renderer" do
    xml = File.read(File.expand_path(
      "../fixtures/iso/document-en.presentation.xml", __dir__
    ))
    doc = Metanorma::Iso::Document::Root.from_xml(xml)
    renderer = Metanorma::Core::Flavors.renderer_for(doc, format: :html)
    expect(renderer).to eq(Metanorma::Iso::Html::Renderer)

    html = Metanorma::Html::Generator.generate(doc)
    expect(html.length).to be > 10_000
  end
end
