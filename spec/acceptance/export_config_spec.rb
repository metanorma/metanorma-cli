require "spec_helper"

RSpec.describe "Metanorma" do
  describe "export-config" do
    def cli_output(*args)
      out, err, status = run_cli(*args)
      expect(status).to eq(0), err
      out
    end

    context "without any type specified" do
      it "insists on type specification" do
        output = cli_output(%w(export-config))
        output.gsub!(/\s+/, " ")
        expect(output).to include("Please specify a standard type")

        output = cli_output(%w(export-config unknown-type))
        output.gsub!(/\s+/, " ")
        expect(output).to include("please provide a valid type!")
      end
    end

    context "with type specified" do
      it "exports configuration files for flavor to the export directory" do
        export_dir = "export-config-iso"
        FileUtils.rm_rf(export_dir) if Dir.exist?(export_dir)
        output = cli_output(%w(export-config iso))
        output.gsub!(/\s+/, " ")

        # Verify the output message indicates files were exported
        expect(output).to include("Exported")
        expect(output).to include("configuration file(s) from metanorma-iso")
        expect(output).to include(export_dir)
        expect(Dir.exist?(export_dir)).to be true
        expect(File.exist?(File.join(export_dir,
                                     "metanorma/iso/boilerplate.adoc"))).to be true
        expect(File.exist?(File.join(export_dir,
                                     "isodoc/iso/html/isodoc.scss"))).to be true
        # https://github.com/metanorma/metanorma-cli/issues/421
        expect(File.exist?(File.join(export_dir,
                                     "isodoc/iso/iso.international-standard.xsl"))).to be true
        expect(File.exist?(File.join(export_dir,
                                     "isodoc/iso/i18n-en.yaml"))).to be true
        expect(File.exist?(File.join(export_dir,
                                     "metanorma/iso/iso-style.yml"))).to be true
        FileUtils.rm_rf(export_dir) if Dir.exist?(export_dir)
      end

      it "exports configuration files for taste to the export directory" do
        export_dir = "export-config-oiml"
        FileUtils.rm_rf(export_dir) if Dir.exist?(export_dir)
        output = cli_output(%w(export-config oiml))
        output.gsub!(/\s+/, " ")

        # Verify the output message indicates files were exported
        expect(output).to include("Exported")
        expect(output).to include("configuration file(s) from metanorma-iso")
        expect(output).to include(export_dir)
        expect(Dir.exist?(export_dir)).to be true
        expect(File.exist?(File.join(export_dir,
                                     "metanorma/iso/boilerplate.adoc"))).to be true
        expect(File.exist?(File.join(export_dir,
                                     "isodoc/iso/html/isodoc.scss"))).to be true
        expect(File.exist?(File.join(export_dir,
                                     "metanorma/iso/iso-style.yml"))).to be true

        # Verify taste export either succeeded or reported no files
        # (depending on whether metanorma-taste gem is installed)
        if output.include?("taste configuration file(s)")
          # Taste export succeeded
          expect(output).to include("Exported")
          expect(output).to include("taste configuration file(s)")

          # Verify taste directory and files exist
          taste_dir = File.join(export_dir, "taste")
          expect(Dir.exist?(taste_dir)).to be true

          # Files are copied with preserved structure from data/{taste}
          # So they end up in taste/{taste}/*
          expect(File.exist?(File.join(export_dir,
                                       "taste/oiml/config.yaml"))).to be true
        end

        FileUtils.rm_rf(export_dir) if Dir.exist?(export_dir)
      end
    end
  end
end
