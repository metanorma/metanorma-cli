require "metanorma"
# frozen_string_literal: true

RSpec.describe "Metanorma" do
  let(:source_dir) { Pathname.new(__dir__).parent.join("fixtures") }

  around(:each) do |example|
    Dir.mktmpdir("rspec-") do |dir|
      Dir.chdir(dir) { example.run }
    end
  end

  describe "site generate" do
    context "with --changed-since on an older metanorma gem" do
      before do
        old_parse = Class.new { def self.parse(file) = file }.method(:parse)
        allow(Metanorma::Collection).to receive(:method).and_call_original
        allow(Metanorma::Collection).to receive(:method).with(:parse)
          .and_return(old_parse)
        allow(Metanorma::Cli::Compiler).to receive(:compile)
      end

      let(:command) do
        %W(site generate #{source_dir} -o #{Dir.pwd}
           -c #{source_dir.join('metanorma.yml')} --changed-since ed10)
      end

      it "reports the version before compiling", :aggregate_failures do
        output, err, status = run_cli(command)
        expect(status).to eq(0), err
        expect(output).to include("--changed-since needs a metanorma gem",
                                  "installed metanorma #{Metanorma::VERSION}")
        expect(Metanorma::Cli::Compiler).not_to have_received(:compile)
      end
    end

    it "generate a mini site" do
      output_dir = Dir.pwd
      allow(Metanorma::Cli::SiteGenerator).to receive(:generate!)
        .and_call_original
      allow(Metanorma::Cli::Compiler).to receive(:compile)
      command = %W(site generate #{source_dir} -o #{output_dir})

      output, err, status = run_cli(command)

      expect(status).to eq(0), err
      expect(output).to include("Site has been generated at #{output_dir}")
      expect(Metanorma::Cli::SiteGenerator).to have_received(:generate!).with(
        source_dir,
        {
          output_dir: output_dir,
          progress: false,
          install_fonts: true,
          no_valid: false,
        },
        {
          progress: false,
          install_fonts: true,
          novalid: false,
        },
      )

      expect(Metanorma::Cli::Compiler).to have_received(:compile)
        .at_least(:once)
        .with(
          kind_of(String),
          hash_including(format: :asciidoc, output_dir: kind_of(Pathname),
                         site_generate: true),
        )
    end

    it "generate a mini site with extra compile args" do
      output_dir = Dir.pwd
      allow(Metanorma::Cli::SiteGenerator).to receive(:generate!)
        .and_call_original
      allow(Metanorma::Cli::Compiler).to receive(:compile)
      command = %W(site generate #{source_dir} -o #{output_dir}
                   --continue-without-fonts -S)

      output, err, status = run_cli(command)

      expect(status).to eq(0), err
      expect(output).to include("Site has been generated at #{output_dir}")
      expect(Metanorma::Cli::SiteGenerator).to have_received(:generate!).with(
        source_dir,
        {
          output_dir: output_dir,
          progress: false,
          continue_without_fonts: true,
          strict: true,
          install_fonts: true,
          no_valid: false,
        },
        continue_without_fonts: true,
        progress: false,
        strict: true,
        install_fonts: true,
        novalid: false,
      )

      expect(Metanorma::Cli::Compiler).to have_received(:compile)
        .at_least(:once)
        .with(
          kind_of(String),
          hash_including(
            format: :asciidoc,
            output_dir: kind_of(Pathname),
            continue_without_fonts: true,
            strict: true,
          ),
        )
    end

    it "generate a mini site with selected output formats" do
      output_dir = Dir.pwd
      allow(Metanorma::Cli::SiteGenerator).to receive(:generate!)
        .and_call_original
      allow(Metanorma::Cli::Compiler).to receive(:compile)
      command = %W(site generate #{source_dir} -o #{output_dir} -x rxl)

      output, err, status = run_cli(command)

      expect(status).to eq(0), err
      expect(output).to include("Site has been generated at #{output_dir}")
      expect(Metanorma::Cli::Compiler).to have_received(:compile)
        .at_least(:once)
        .with(
          kind_of(String),
          hash_including(format: :asciidoc, extensions: "rxl"),
        )
    end

    it "usages pwd as default source path" do
      allow(Metanorma::Cli::SiteGenerator).to receive(:generate!)

      _out, err, status = run_cli(%w(site generate))

      expect(status).to eq(0), err
      expect(Metanorma::Cli::SiteGenerator).to have_received(:generate!).with(
        Pathname.pwd, any_args
      )
    end

    it "supports custom template for site" do
      template_dir = "./tmp/template"
      stylesheet_path = "./tmp/template/style.css"
      allow(Metanorma::Cli::SiteGenerator).to receive(:generate!)

      command = %W(
        site generate #{source_dir}
        --template-dir #{template_dir}
        --stylesheet #{stylesheet_path}
      )

      _out, err, status = run_cli(command)

      expect(status).to eq(0), err
      expect(Metanorma::Cli::SiteGenerator).to have_received(:generate!).with(
        source_dir,
        hash_including(template_dir: Pathname.pwd.join(template_dir),
                       stylesheet: Pathname.pwd.join(stylesheet_path)),
        progress: false,
        install_fonts: true,
        novalid: false,
      )
    end
  end

  describe "failure" do
    before do
      fatals = [
        "Fatal error 1",
        "Fatal error 2",
        "Fatal error 3",
      ]
      allow(Metanorma::Cli::Compiler).to receive(:compile)
        .and_return(fatals, [])
    end

    it "returns non-zero status code on fatal error" do
      command = %W(site generate #{source_dir})

      out, _err, status = run_cli(command)

      expect(status).to eq(-1)
      expect(out).not_to include("Site has been generated")
    end

    it "print UI.error on fatal errors" do
      command = %W(site generate #{source_dir})

      _out, err, status = run_cli(command)

      expect(status).to eq(-1)
      expect(err).to include("Fatal compilation error(s)")
    end
  end
end
