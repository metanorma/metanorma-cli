require "spec_helper"

RSpec.describe "Metanorma" do
  describe "json output format" do
    it "documents `-x json` in compile help" do
      output = capture_stdout { Metanorma::Cli.start(%w(help compile)) }

      expect(output).to include("metanorma compile -t iso -x json")
    end

    it "lists json in the iso format table, from the core harness formats" do
      output = capture_stdout { Metanorma::Cli.start(%w(list-doctypes iso)) }
      output.gsub!(/\s+/, " ")

      expect(output).to match(/\band json\b/)
    end

    context "when Metanorma has no harness format registry" do
      before do
        hide_const("Metanorma::Compile::CompileOptions::HARNESS_OUTPUT_FORMATS")
      end

      it "still lists the formats registered by the ISO processor" do
        output = capture_stdout { Metanorma::Cli.start(%w(list-extensions iso)) }

        expect(output).to match(/^Supported extensions: (?!.*\bjson\b)xml, /)
      end
    end

    context "when the registry exposes a json output format" do
      let(:processor) do
        Struct.new(:input_format, :output_formats)
          .new(:asciidoc, { xml: "xml", json: "json" })
      end

      before do
        allow(Metanorma::Registry.instance).to receive(:processors)
          .and_return(iso: processor)
      end

      it "lists json in the format table, read from the registry" do
        output = capture_stdout { Metanorma::Cli.start(%w(list-doctypes iso)) }
        output.gsub!(/\s+/, " ")

        expect(output).to include("iso asciidoc xml, json and mko")
      end
    end
  end
end
