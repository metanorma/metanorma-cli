require "spec_helper"

RSpec.describe "Metanorma" do
  describe "json output format" do
    it "documents JSON output with the ITU flavor in compile help" do
      output = capture_stdout { Metanorma::Cli.start(%w(help compile)) }

      example = "metanorma compile -t itu -x json document.adoc"
      expect(output).to include(example)
    end

    it "lists json in the iso format table, from the core harness formats" do
      output = capture_stdout { Metanorma::Cli.start(%w(list-doctypes iso)) }
      output.gsub!(/\s+/, " ")

      expect(output).to match(/\biso asciidoc .*\band json\b/)
    end

    it "lists json among the extensions supported by the ICC taste" do
      output = capture_stdout { Metanorma::Cli.start(%w(list-extensions icc)) }

      expect(output).to match(/^Supported extensions: .*\bjson\b/)
    end

    it "lists json in the ICC format table" do
      output = capture_stdout { Metanorma::Cli.start(%w(list-doctypes icc)) }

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
          command = ["list-doctypes", flavor]
          output = capture_stdout { Metanorma::Cli.start(command) }

          expect(output.gsub(/\s+/, " "))
            .to match(/\b#{flavor} asciidoc .*\band json\b/)
        end

        it "lists JSON in the #{flavor} supported extensions" do
          command = ["list-extensions", flavor]
          output = capture_stdout { Metanorma::Cli.start(command) }

          expect(output).to match(/^Supported extensions: .*\bjson\b/)
        end
      end
    end

    context "without the optional MKO exporter" do
      let(:source) { "sample-file.adoc" }

      before do
        allow(Kernel).to receive(:require).and_call_original
        allow(Kernel).to receive(:require).with("metanorma/mko")
          .and_raise(LoadError)
      end

      it "omits mko from the ISO format table" do
        output = capture_stdout { Metanorma::Cli.start(%w(list-doctypes iso)) }

        expect(output).to match(/^iso\s+asciidoc\s+(?!.*\bmko\b)/)
      end

      ["mko", "json, mko", "MKO"].each do |formats|
        it "rejects #{formats.inspect} with the MKO dependency message" do
          with_fixture_in_tmpdir(source) do
            command = %w(compile -t iso --no-install-fonts -x)
            expect { Metanorma::Cli.start(command + [formats, source]) }
              .to raise_error(SystemExit, /requires the metanorma-mko gem/)
          end
        end
      end
    end

    context "with the optional MKO exporter" do
      let(:source) { "spec/fixtures/sample-file.adoc" }
      let(:compiler) do
        instance_double(Metanorma::Compile, compile: nil, errors: [])
      end

      before do
        allow(Kernel).to receive(:require).and_call_original
        allow(Kernel).to receive(:require).with("metanorma/mko")
          .and_return(false)
        allow(Kernel).to receive(:require).with("metanorma/mko/model")
          .and_return(false)
      end

      it "lists MKO alongside JSON when the exporter is already loaded" do
        output = capture_stdout { Metanorma::Cli.start(%w(list-extensions iso)) }

        expect(output)
          .to match(/^Supported extensions: (?=.*\bjson\b).*\bmko\b/)
      end

      it "passes an explicit MKO request to the compiler" do
        allow(Metanorma::Compile).to receive(:new).and_return(compiler)
        command = %w(compile -t iso -x json,mko --no-install-fonts) << source
        Metanorma::Cli.start(command)

        expect(compiler).to have_received(:compile)
          .with(source, hash_including(extension_keys: %i(json mko)))
      end
    end

    context "when the exporter model cannot load" do
      before do
        allow(Kernel).to receive(:require).and_call_original
        allow(Kernel).to receive(:require).with("metanorma/mko")
          .and_return(false)
        allow(Kernel).to receive(:require).with("metanorma/mko/model")
          .and_raise(NameError)
      end

      it "rejects the MKO request" do
        command = %w(compile -t iso -x mko --no-install-fonts)
        command << "spec/fixtures/sample-file.adoc"
        expect { Metanorma::Cli.start(command) }
          .to raise_error(SystemExit, /requires the metanorma-mko gem/)
      end
    end

    context "when Metanorma has no harness format registry" do
      before do
        hide_const("Metanorma::Compile::CompileOptions::HARNESS_OUTPUT_FORMATS")
      end

      it "still lists the formats registered by the ISO processor" do
        command = %w(list-extensions iso)
        output = capture_stdout { Metanorma::Cli.start(command) }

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
        output = capture_stdout { Metanorma::Cli.start(%w(list-doctypes iso)) }
        output.gsub!(/\s+/, " ")

        expect(output).to match(/\biso asciidoc xml(?:,| and) json\b/)
      end
    end
  end
end
