require "spec_helper"

RSpec.describe "Metanorma" do
  describe "list-doctypes" do
    def cli_output(*args)
      out, err, status = run_cli(*args)
      expect(status).to eq(0), err
      out
    end

    context "without any type specified" do
      it "list details for supported doctypes" do
        output = cli_output(%w(list-doctypes))
        output.gsub!(/\s+/, " ")

        expect(output).to include("Type Input Supported output format")
        expect(output).to include("standoc asciidoc xml, presentation, rxl")
        expect(output).to include("icc asciidoc xml, html, pdf, doc, " \
                                  "presentation, mko and json")
      end
    end

    context "with type specified" do
      it "list out the details for that type" do
        output = cli_output(%w(list-doctypes iso))
        output.gsub!(/\s+/, " ")

        expect(output).to include("Type Input Supported output format")
        expect(output).to include("iso asciidoc xml, presentation, rxl, html")
        expect(output).not_to include("icc asciidoc")

        output = cli_output(%w(list-doctypes icc))
        output.gsub!(/\s+/, " ")

        expect(output).to include("Type Input Supported output format")
        expect(output).not_to include("iso asciidoc xml, presentation, rxl, html")
        expect(output).to include("icc asciidoc xml, html, pdf, doc, " \
                                  "presentation, mko and json")
      end

      it "lists direct flavors from their registered processors" do
        output = cli_output(%w(list-doctypes oiml))
        output.gsub!(/\s+/, " ")

        expect(output).to include("Type Input Supported output format")
        expect(output).to include("oiml asciidoc xml, html, pdf, doc, " \
                                  "oimlsts, mko and json")
        expect(output).not_to include("iso asciidoc")

        output = cli_output(%w(list-doctypes pdfa))
        output.gsub!(/\s+/, " ")

        expect(output).to include("pdfa asciidoc xml, html, pdf, mko and json")
      end
    end
  end
end
