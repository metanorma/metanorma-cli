require "spec_helper"

RSpec.describe "Metanorma" do
  describe "list-extensions" do
    before do
      allow(Kernel).to receive(:require).and_call_original
      allow(Kernel).to receive(:require).with("metanorma/mko")
        .and_raise(LoadError)
    end

    it "lists available extensions for a type" do
      command = %w(list-extensions iso)
      output = capture_stdout { Metanorma::Cli.start(command) }
      expect(output).to include("Supported extensions: xml, presentation, " \
                                "rxl, html")

      command = %w(list-extensions icc)
      output = capture_stdout { Metanorma::Cli.start(command) }
      expect(output).to include("Supported extensions: xml, html, pdf, doc, " \
                                "presentation and json")
      expect(output).to include("Base flavor: iso")
      expect(output).to include("Flavor extensions: xml, presentation, rxl, " \
                                "html, doc, docx, pdf, sts, " \
                                "isosts, sts_html and json")
    end

    it "lists direct flavors from their registered processors" do
      command = %w(list-extensions oiml)
      output = capture_stdout { Metanorma::Cli.start(command) }
      expect(output).to include("Supported extensions: xml, html, pdf, doc, " \
                                "oimlsts and json.")
      expect(output).to include("Base flavor: iso")
      expect(output).to include("Flavor extensions: xml, presentation, rxl, " \
                                "html, doc, docx, pdf, sts, isosts, " \
                                "sts_html and json")

      command = %w(list-extensions pdfa)
      output = capture_stdout { Metanorma::Cli.start(command) }
      expect(output).to include("Supported extensions: xml, html, pdf and " \
                                "json.")
      expect(output).to include("Base flavor: ribose")
      expect(output).to include("Flavor extensions: html, doc, xml, " \
                                "presentation, rxl, docx, pdf and json")
    end

    it "lists the IALA direct flavor over the IHO pipeline" do
      Metanorma::Cli.load_flavors
      unless Metanorma::Registry.instance.find_processor(:iala)
        skip "metanorma-iala is not installed"
      end

      command = %w(list-extensions iala)
      output = capture_stdout { Metanorma::Cli.start(command) }
      expect(output).to include("Supported extensions: xml, html, doc, pdf, " \
                                "rxl and json.")
      expect(output).to include("Base flavor: iho")
      expect(output).to include("Flavor extensions: html, doc, xml, " \
                                "presentation, rxl, docx, pdf and json")
    end

    it "lists all extensions if no type specified" do
      command = %w(list-extensions)
      output = capture_stdout { Metanorma::Cli.start(command) }

      expect(output).to include("iso: xml, presentation, rxl, html")
      expect(output).to include("cc: html, doc, xml, presentation, rxl, " \
                                "pdf, docx and json")
      expect(output).to include("ietf: rxl, xml, rfc, html, txt, pdf and json")
      expect(output).to include("icc (base flavor: iso): xml, html, pdf, " \
                                "doc, presentation and json. " \
                                "(Flavor extensions: " \
                                "xml, presentation, rxl, html, " \
                                "doc, docx, pdf, sts, isosts, sts_html " \
                                "and json).")
      expect(output).to include("oiml (base flavor: iso): xml, html, pdf, " \
                                "doc, oimlsts and json.")
      expect(output).to include("pdfa (base flavor: ribose): xml, html, " \
                                "pdf and json.")
    end

    it "gracefully handles invalid types" do
      command = %w(list-extensions iso-invalid)
      output = capture_stdout { Metanorma::Cli.start(command) }

      expect(output).to include("Couldn't load iso-invalid, please provide")
    end
  end
end
