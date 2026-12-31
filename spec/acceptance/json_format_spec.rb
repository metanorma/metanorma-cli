require "spec_helper"
require "metanorma"

RSpec.describe "Metanorma" do
  describe "json output format" do
    def cli_output(*args)
      out, err, status = run_cli(*args)
      expect(status).to eq(0), err
      out
    end

    it "documents JSON output with the ITU flavor in compile help" do
      output = cli_output(%w(help compile))

      example = "metanorma compile -t itu -x json document.adoc"
      expect(output).to include(example)
    end

    it "lists json in the iso format table, from the core harness formats" do
      output = cli_output(%w(list-doctypes iso))
      output.gsub!(/\s+/, " ")

      expect(output).to match(/\biso asciidoc .*\band json\b/)
    end

    it "lists json among the extensions supported by the ICC taste" do
      output = cli_output(%w(list-extensions icc))

      expect(output).to match(/^Supported extensions: .*\bjson\b/)
    end

    it "lists json in the ICC format table" do
      output = cli_output(%w(list-doctypes icc))

      expect(output.gsub(/\s+/, " ")).to match(/\bicc asciidoc .*\bjson\b/)
    end

    context "with ISO processor metadata available without its converter" do
      let(:processor) do
        Struct.new(:input_format, :output_formats)
          .new(:asciidoc, { xml: "xml", pdf: "pdf" })
      end

      before do
        allow(Metanorma::Registry.instance).to receive(:processors)
          .and_return(iso: processor)
      end

      %w(iso icc).each do |flavor|
        it "lists JSON in the #{flavor} format table" do
          output = cli_output("list-doctypes", flavor)

          expect(output.gsub(/\s+/, " "))
            .to match(/\b#{flavor} asciidoc .*\band json\b/)
        end

        it "lists JSON in the #{flavor} supported extensions" do
          output = cli_output("list-extensions", flavor)

          expect(output).to match(/^Supported extensions: .*\bjson\b/)
        end
      end
    end

    context "with the bundled MKO exporter" do
      let(:source) { "spec/fixtures/sample-file.adoc" }
      let(:compiler) do
        instance_double(Metanorma::Compile, compile: nil, errors: [])
      end

      it "recognises the MKO exporter bundled in the metanorma gem" do
        output = cli_output(%w(list-doctypes iso))

        expect(output.gsub(/\s+/, " "))
          .to match(/\biso asciidoc .*\bmko\b/)
      end

      it "lists MKO alongside JSON" do
        output = cli_output(%w(list-extensions iso))

        expect(output)
          .to match(/^Supported extensions: (?=.*\bjson\b).*\bmko\b/)
      end

      it "passes an explicit MKO request to the compiler" do
        allow(Metanorma::Compile).to receive(:new).and_return(compiler)
        command = %w(compile -t iso -x json,mko --no-install-fonts) << source
        _out, err, status = run_cli(command)

        expect(status).to eq(0), err
        expect(err).to eq("")
        expect(compiler).to have_received(:compile)
          .with(source, hash_including(extension_keys: %i(json mko)))
      end
    end

    context "when the bundled MKO exporter is unavailable" do
      before do
        require "metanorma/mko/model"
        hide_const("Metanorma::Mko")
      end

      it "rejects an explicit MKO request" do
        with_fixture_in_tmpdir("sample-file.adoc") do
          out, err, status = run_cli(
            "compile", "-t", "iso", "--no-install-fonts", "-x", "mko",
            "sample-file.adoc"
          )

          expect(status).to eq(1)
          expect(out).to eq("")
          expect(err).to include("MKO output requires the MKO exporter " \
                                 "bundled in the metanorma gem")
        end
      end
    end

    context "when Metanorma has no harness format registry" do
      before do
        hide_const("Metanorma::Compile::CompileOptions::HARNESS_OUTPUT_FORMATS")
      end

      it "still lists the formats registered by the ISO processor" do
        output = cli_output(%w(list-extensions iso))

        expect(output).to match(/^Supported extensions: (?!.*\bjson\b)xml, /)
      end
    end

    context "when the registry exposes a json output format" do
      let(:processor) do
        Struct.new(:input_format, :output_formats)
          .new(:asciidoc, { xml: "xml", json: "json" })
      end

      before do
        hide_const("Metanorma::Compile::CompileOptions::HARNESS_OUTPUT_FORMATS")
        allow(Metanorma::Registry.instance).to receive(:processors)
          .and_return(iso: processor)
      end

      it "lists json in the format table, read from the registry" do
        output = cli_output(%w(list-doctypes iso))
        output.gsub!(/\s+/, " ")

        expect(output).to match(/\biso asciidoc xml(?:,| and) json\b/)
      end
    end
  end
end
