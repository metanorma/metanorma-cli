require "spec_helper"

RSpec.describe "Metanorma" do
  describe "list-extensions" do
    def cli_output(*args)
      out, err, status = run_cli(*args)
      expect(status).to eq(0), err
      out
    end

    it "lists available extensions for a type" do
      output = cli_output(%w(list-extensions iso))
      expect(output).to include("Supported extensions: xml, presentation, " \
                                "rxl, html, doc, docx, pdf, sts, isosts, " \
                                "sts_html, mko and json.")

      output = cli_output(%w(list-extensions icc))
      expect(output).to include("Supported extensions: xml, html, pdf, doc, " \
                                "presentation, mko and json.")
      expect(output).to include("Base flavor: iso")
      expect(output).to include("Flavor extensions: xml, presentation, rxl, " \
                                "html, doc, docx, pdf, sts, " \
                                "isosts, sts_html, mko and json")
    end

    it "lists direct flavors from their registered processors" do
      output = cli_output(%w(list-extensions oiml))
      expect(output).to include("Supported extensions: xml, html, pdf, doc, " \
                                "oimlsts, mko and json.")
      expect(output).to include("Base flavor: iso")
      expect(output).to include("Flavor extensions: xml, presentation, rxl, " \
                                "html, doc, docx, pdf, sts, isosts, " \
                                "sts_html, mko and json")

      output = cli_output(%w(list-extensions pdfa))
      expect(output).to include("Supported extensions: xml, html, pdf, " \
                                "mko and json.")
      expect(output).to include("Base flavor: ribose")
      expect(output).to include("Flavor extensions: html, doc, xml, " \
                                "presentation, rxl, docx, pdf, mko and json")
    end

    it "lists the IALA direct flavor over the IHO pipeline" do
      Metanorma::Cli.load_flavors
      unless Metanorma::Registry.instance.find_processor(:iala)
        skip "metanorma-iala is not installed"
      end

      output = cli_output(%w(list-extensions iala))
      expect(output).to include("Supported extensions: xml, html, doc, pdf, " \
                                "rxl, mko and json.")
      expect(output).to include("Base flavor: iho")
      expect(output).to include("Flavor extensions: html, doc, xml, " \
                                "presentation, rxl, docx, pdf, mko and json")
    end

    it "lists all extensions if no type specified" do
      output = cli_output(%w(list-extensions))

      expect(output).to include("iso: xml, presentation, rxl, html")
      expect(output).to include("cc: html, doc, xml, presentation, rxl, " \
                                "pdf, docx, mko and json")
      expect(output).to include("ietf: rxl, xml, rfc, html, txt, pdf, " \
                                "mko and json")
      expect(output).to include("icc (base flavor: iso): xml, html, pdf, " \
                                "doc, presentation, mko and json. " \
                                "(Flavor extensions: " \
                                "xml, presentation, rxl, html, " \
                                "doc, docx, pdf, sts, isosts, sts_html, " \
                                "mko and json).")
      expect(output).to include("oiml (base flavor: iso): xml, html, pdf, " \
                                "doc, oimlsts, mko and json.")
      expect(output).to include("pdfa (base flavor: ribose): xml, html, " \
                                "pdf, mko and json.")
    end

    it "gracefully handles invalid types" do
      output = cli_output(%w(list-extensions iso-invalid))

      expect(output).to include("Couldn't load iso-invalid, please provide")
    end
  end
end
