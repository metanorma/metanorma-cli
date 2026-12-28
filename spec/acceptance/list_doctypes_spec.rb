require "spec_helper"

RSpec.describe "Metanorma" do
  describe "list-doctypes" do
    before do
      allow(Kernel).to receive(:require).and_call_original
      allow(Kernel).to receive(:require).with("metanorma/mko")
        .and_raise(LoadError)
    end

    context "without any type specified" do
      it "list details for supported doctypes" do
        command = %w(list-doctypes)
        output = capture_stdout { Metanorma::Cli.start(command) }
        output.gsub!(/\s+/, " ")

        expect(output).to include("Type Input Supported output format")
        expect(output).to include("standoc asciidoc xml, presentation, rxl")
        expect(output).to include("icc asciidoc xml, html, pdf, doc, " \
                                  "presentation and json")
      end
    end

    context "with type specified" do
      it "list out the details for that type" do
        command = %w(list-doctypes iso)
        output = capture_stdout { Metanorma::Cli.start(command) }
        output.gsub!(/\s+/, " ")
        warn output

        expect(output).to include("Type Input Supported output format")
        expect(output).to include("iso asciidoc xml, presentation, rxl, html")
        expect(output).not_to include("icc asciidoc")

        command = %w(list-doctypes icc)
        output = capture_stdout { Metanorma::Cli.start(command) }
        output.gsub!(/\s+/, " ")

        expect(output).to include("Type Input Supported output format")
        expect(output).not_to include("iso asciidoc xml, presentation, rxl, html")
        expect(output).to include("icc asciidoc xml, html, pdf, doc, " \
                                  "presentation and json")
      end

      it "lists direct flavors from their registered processors" do
        command = %w(list-doctypes oiml)
        output = capture_stdout { Metanorma::Cli.start(command) }
        output.gsub!(/\s+/, " ")

        expect(output).to include("Type Input Supported output format")
        expect(output).to include("oiml asciidoc xml, html, pdf, doc, " \
                                  "oimlsts and json")
        expect(output).not_to include("iso asciidoc")

        command = %w(list-doctypes pdfa)
        output = capture_stdout { Metanorma::Cli.start(command) }
        output.gsub!(/\s+/, " ")

        expect(output).to include("pdfa asciidoc xml, html, pdf and json")
      end
    end
  end
end
