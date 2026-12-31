require "spec_helper"

RSpec.describe "Metanorma" do
  describe "compile" do
    it "compile a document to desire document type" do
      command = %W(compile -t iso #{sample_asciidoc_file})
      allow(Metanorma::Cli::Compiler).to receive(:compile).and_return []

      out, err, status = run_cli(command)

      expect(status).to eq(0), err
      expect(out).to include("[1/1 100%]")
      expect(Metanorma::Cli::Compiler).to have_received(:compile)
        .with(
          sample_asciidoc_file,
          hash_including(
            format: :asciidoc,
            type: "iso",
            progress: false,
            install_fonts: true,
            no_valid: false,
          ),
        )
    end

    it "supports wildcard document selection" do
      sample_file_with_wildcard = fixtures_path.join("*.adoc")
      allow(Metanorma::Cli::Compiler).to receive(:compile).and_return([])

      command = %W(compile -t iso #{sample_file_with_wildcard})
      out, err, status = run_cli(command)

      expect(status).to eq(0), err
      expect(out).to include("100%")
      expect(Metanorma::Cli::Compiler).to have_received(:compile).thrice
      expect(Metanorma::Cli::Compiler).to have_received(:compile)
        .with(
          sample_asciidoc_file,
          hash_including(
            format: :asciidoc,
            type: "iso",
            progress: false,
            install_fonts: true,
            no_valid: false,
          ),
        )
    end
  end

  describe "failure" do
    it "returns the correct status code" do
      out, err, status = run_cli(%w(compile -t iso invalid-file))

      expect(status).to eq(Errno::ENOENT::Errno)
      expect(err).to eq("")
      expect(out).to include("does not exist")
    end
  end

  def fixtures_path
    @fixtures_path ||= Metanorma::Cli.root_path.join("spec", "fixtures")
  end

  def sample_asciidoc_file
    @sample_asciidoc_file ||= fixtures_path.join("sample-file.adoc").to_s
  end
end
