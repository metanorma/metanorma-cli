# rubocop:disable RSpec/ContextWording, RSpec/ExampleLength
# rubocop:disable RSpec/MultipleExpectations
# rubocop:disable RSpec/MultipleMemoizedHelpers, RSpec/NestedGroups
require "spec_helper"
require "open3"
require "tmpdir"
require "base64"

RSpec.describe Metanorma::Cli::SiteGenerator do
  describe ".generate!" do
    def select_files_including_wildcard(files)
      result = files.map do |file|
        file_path = source_path.join(file).to_s
        file_path.to_s.include?("*") ? Dir.glob(file_path) : file_path
      end
      result.flatten!
      result.uniq!
      result
    end

    before do
      # stub external interface calls
      allow(File).to receive(:rename)
      allow(Metanorma::Cli::Compiler).to receive(:compile)
      allow(Metanorma::Cli::Collection).to receive(:render)
      allow(Relaton::Cli::XMLConvertor).to receive(:to_html)
      allow(Relaton::Cli::RelatonFile).to receive(:concatenate)
    end

    let(:asset_folder) { "documents" }

    let(:sources) do
      Dir[File.join(source_path.to_s, "**", "*.adoc")]
    end

    let(:output_directory) do
      tmp_dir.realpath
    end

    let(:asset_directory) do
      output_directory.join(asset_folder).realpath
    end

    let(:source_path) do
      Metanorma::Cli.root_path.join("spec", "fixtures")
    end

    # A directory of standalone documents with no nested collection. The
    # no-manifest scenarios recursively glob **/*.adoc, so they must run off a
    # clean directory: pointing them at spec/fixtures would sweep in the synced
    # dummy_collection fixture as if its modules and templates were loose input.
    let(:standalone_docs_path) do
      Metanorma::Cli.root_path.join("spec", "fixtures", "site_generate_docs")
    end

    let(:manifest_file_path) do
      source_path.join("metanorma.yml")
    end

    let(:manifest_yaml) do
      File.read(manifest_file_path)
    end

    let(:manifest) do
      Metanorma::SiteManifest::Base.from_yaml(manifest_yaml)
    end

    let(:sub_manifest_files) do
      select_files_including_wildcard(
        manifest.metanorma.source.files,
      ).reject { |file| file.to_s.include?("yml") }
    end

    let(:collection_xml_path) do
      "documents.xml"
    end

    context "without manifest file" do
      let(:source_path) { standalone_docs_path }

      it "detects input documents and generate a complete site" do
        described_class.generate!(
          source_path,
          { output_dir: output_directory },
          continue_without_fonts: false,
        )

        expect(Metanorma::Cli::Compiler).to have_received(:compile).with(
          sources.first.to_s,
          baseassetpath: source_path.to_s,
          format: :asciidoc,
          output_dir: asset_directory,
          output_filename_template: nil,
          continue_without_fonts: false,
          site_generate: true,
        )

        expect(Relaton::Cli::RelatonFile).to have_received(:concatenate).with(
          ".", collection_xml_path, title: "", organization: ""
        )
      end

      it "passes --output-filename-template option to compiler" do
        output_filename_template = "output_filename_template"
        described_class.generate!(
          source_path,
          { output_dir: output_directory,
            output_filename_template: output_filename_template },
          continue_without_fonts: false,
        )

        expect(Metanorma::Cli::Compiler).to have_received(:compile).with(
          sources.first.to_s,
          baseassetpath: source_path.to_s,
          format: :asciidoc,
          output_dir: asset_directory,
          output_filename_template: output_filename_template,
          continue_without_fonts: false,
          site_generate: true,
        )
      end

      it "pass --no-progress option to compiler" do
        described_class.generate!(
          source_path,
          { output_dir: output_directory },
          continue_without_fonts: false,
          progress: false,
        )

        expect(Metanorma::Cli::Compiler).to have_received(:compile).with(
          sources.first.to_s,
          baseassetpath: source_path.to_s,
          format: :asciidoc,
          output_dir: asset_directory,
          output_filename_template: nil,
          continue_without_fonts: false,
          progress: false,
          site_generate: true,
        )

        expect(Relaton::Cli::RelatonFile).to have_received(:concatenate).with(
          ".", collection_xml_path, title: "", organization: ""
        )
      end

      it "converts collection xml to html and renames it to index" do
        described_class.generate!(
          source_path,
          { output_dir: output_directory },
          continue_without_fonts: false,
        )

        expect(File).to have_received(:rename).with(
          Pathname.new(collection_xml_path).sub_ext(".html").to_s, "index.html"
        )

        expect(Relaton::Cli::XMLConvertor).to have_received(:to_html).with(
          collection_xml_path, nil, nil
        )
      end
    end

    context "with manifest file" do
      it "uses the manifest to select files" do
        described_class.generate!(
          source_path,
          { output_dir: output_directory,
            config: source_path.join("metanorma.yml") },
          continue_without_fonts: false,
        )

        collection = manifest.metanorma.collection

        sub_manifest_files.each do |manifest_file|
          expect(Metanorma::Cli::Compiler).to have_received(:compile).with(
            source_path.join(manifest_file).to_s,
            baseassetpath: source_path.to_s,
            format: :asciidoc,
            output_dir: output_directory.join(asset_folder),
            output_filename_template:
              "your-filename-template-{{ document.docidentifier }}",
            continue_without_fonts: false,
            site_generate: true,
          )
        end

        expect(Metanorma::Cli::Compiler).to have_received(:compile).exactly(
          sub_manifest_files.uniq.count,
        ).times

        expect(Relaton::Cli::RelatonFile).to have_received(:concatenate).with(
          ".",
          collection_xml_path,
          title: collection.name,
          organization: collection.organization,
        )
      end

      context "with manifest specifying template.output_filename" do
        let(:template_output_filename) { "{{ document.title }}" }
        let(:collection_name) { "My Collection" }
        let(:collection_org) { "My Organization" }
        let(:template_stylesheet) { "stylesheet.css" }
        let(:template_path) { "path/to/template" }

        let(:expected_base_path) { source_path.realpath }
        let(:expected_stylesheet_path) do
          expected_base_path.join(template_stylesheet)
        end
        let(:expected_template_path) do
          expected_base_path.join(template_path)
        end

        let(:manifest_yaml) { <<~YAML }
          metanorma:
            source:
              files:
                - "*.adoc"
            collection:
              name: #{collection_name.inspect}
              organization: #{collection_org.inspect}
            template:
              stylesheet: #{template_stylesheet.inspect}
              output_filename: #{template_output_filename.inspect}
              path: #{template_path.inspect}
        YAML

        it "handles output_filename_template from manifest" do
          allow(File).to receive(:read)
            .with(manifest_file_path.to_s)
            .and_return(manifest_yaml)
          described_class.generate!(
            source_path,
            { output_dir: output_directory,
              config: manifest_file_path },
            continue_without_fonts: false,
          )

          sub_manifest_files.each do |manifest_file|
            expect(Metanorma::Cli::Compiler).to have_received(:compile).with(
              source_path.join(manifest_file).to_s,
              baseassetpath: source_path.to_s,
              format: :asciidoc,
              output_dir: output_directory.join(asset_folder),
              output_filename_template: template_output_filename,
              continue_without_fonts: false,
              site_generate: true,
            )

            expect(Relaton::Cli::RelatonFile)
              .to have_received(:concatenate)
              .with(".",
                    collection_xml_path,
                    title: collection_name,
                    organization: collection_org)

            expect(File).to have_received(:rename).with(
              Pathname.new(collection_xml_path)
                .sub_ext(".html").to_s,
              "index.html",
            )

            expect(Relaton::Cli::XMLConvertor).to have_received(:to_html).with(
              collection_xml_path,
              expected_stylesheet_path,
              expected_template_path,
            )
          end
        end
      end

      it "handles collection generation properly" do
        allow(Metanorma::Cli::Collection).to receive(:render)

        described_class.generate!(
          source_path,
          {
            output_dir: output_directory,
            config: source_path.join("metanorma.yml"),
            site_generate: true,
          },
          continue_without_fonts: false,
        )

        [
          "collection_with_options.yml",
          "collection_with_options2.yml",
        ].map do |file|
          expect(Metanorma::Cli::Collection).to have_received(:render).with(
            source_path.join(file).to_s,
            output_dir: asset_directory,
            compile: { continue_without_fonts: false },
            site_generate: true,
          )
        end
      end
    end

    context "with output format extensions" do
      let(:collection_name) { "Ext Collection" }
      let(:collection_org) { "Ext Org" }

      let(:manifest_with_extensions) { <<~YAML }
        metanorma:
          source:
            files:
              - "*.adoc"
          collection:
            name: #{collection_name.inspect}
            organization: #{collection_org.inspect}
          extensions:
            - html
            - rxl
      YAML

      it "passes the manifest extensions: list to the compiler" do
        allow(File).to receive(:read).and_call_original
        allow(File).to receive(:read)
          .with(manifest_file_path.to_s)
          .and_return(manifest_with_extensions)

        described_class.generate!(
          source_path,
          { output_dir: output_directory, config: manifest_file_path },
          continue_without_fonts: false,
        )

        expect(Metanorma::Cli::Compiler).to have_received(:compile).with(
          kind_of(String),
          hash_including(extensions: "html,rxl"),
        ).at_least(:once)
      end

      it "passes the CLI extensions to the compiler" do
        described_class.generate!(
          source_path,
          { output_dir: output_directory },
          continue_without_fonts: false,
          extensions: "rxl",
        )

        expect(Metanorma::Cli::Compiler).to have_received(:compile).with(
          kind_of(String),
          hash_including(extensions: "rxl"),
        ).at_least(:once)
      end

      it "lets the CLI extensions override the manifest" do
        allow(File).to receive(:read).and_call_original
        allow(File).to receive(:read)
          .with(manifest_file_path.to_s)
          .and_return(manifest_with_extensions)

        described_class.generate!(
          source_path,
          { output_dir: output_directory, config: manifest_file_path },
          continue_without_fonts: false,
          extensions: "pdf",
        )

        expect(Metanorma::Cli::Compiler).to have_received(:compile).with(
          kind_of(String), hash_including(extensions: "pdf")
        ).at_least(:once)

        expect(Metanorma::Cli::Compiler).not_to have_received(:compile).with(
          kind_of(String), hash_including(extensions: "html,rxl")
        )
      end

      it "overrides each collection's own format: with the extensions" do
        allow(Metanorma::Cli::Collection).to receive(:render)

        described_class.generate!(
          source_path,
          {
            output_dir: output_directory,
            config: source_path.join("metanorma.yml"),
            site_generate: true,
          },
          continue_without_fonts: false,
          extensions: "rxl",
        )

        expect(Metanorma::Cli::Collection).to have_received(:render).with(
          source_path.join("collection_with_options.yml").to_s,
          hash_including(format: ["rxl"]),
        ).at_least(:once)
      end

      # metanorma-cli#495: change-aware builds of the site's collections.
      def generate_site(**options)
        described_class.generate!(
          source_path,
          { output_dir: output_directory,
            config: source_path.join("metanorma.yml") }.merge(options),
        )
      end

      it "passes --changed-since to each collection render" do
        generate_site(changed_since: "HEAD")
        expect(Metanorma::Cli::Collection).to have_received(:render).with(
          source_path.join("collection_with_options.yml").to_s,
          hash_including(changed_since: "HEAD"),
        ).at_least(:once)
      end

      it "renders collections without changed_since by default" do
        generate_site
        expect(Metanorma::Cli::Collection).not_to have_received(:render)
          .with(kind_of(String), hash_including(:changed_since))
      end

      it "does not set extensions when none are requested" do
        described_class.generate!(
          source_path,
          { output_dir: output_directory },
          continue_without_fonts: false,
        )

        expect(Metanorma::Cli::Compiler).not_to have_received(:compile).with(
          kind_of(String), hash_including(:extensions)
        )
      end
    end

    context "with --changed-since" do
      let(:root) { Pathname.new(Dir.mktmpdir("site-changed-since-")).realpath }
      let(:repo_dir) { root.join("repo") }
      let(:output_dir) { root.join("output") }

      def write(path, content)
        file = repo_dir.join(path)
        file.dirname.mkpath
        File.write(file, content)
        file
      end

      def git(*args)
        _, err, status = Open3.capture3(
          "git", "-C", repo_dir.to_s,
          "-c", "user.name=Spec", "-c", "user.email=spec@example.com",
          "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false", *args
        )
        raise err unless status.success?
      end

      def stub_compile_writing_output
        allow(Metanorma::Cli::Compiler).to receive(:compile) do |file, opts|
          html = Pathname.new(opts[:output_dir])
            .join("#{File.basename(file, '.adoc')}.html")
          File.write(html, "compiled #{File.basename(file)}")
          []
        end
      end

      def output_html(name)
        file = output_dir.join("documents", "#{name}.html")
        file.dirname.mkpath
        File.write(file, "existing #{name}")
        file
      end

      before do
        repo_dir.mkpath
        git("init", "-q")
        write("doc-one.adoc",
              "= One\n:update-records: updates.yaml\n\nBody one.\n")
        write("updates.yaml", "one: []\n")
        write("doc-two.adoc", "= Two\n\ninclude::chrome.yaml[]\n")
        write("chrome.yaml", "title: Two\n")
        git("add", "doc-one.adoc", "doc-two.adoc", "updates.yaml",
            "chrome.yaml")
        git("commit", "-q", "-m", "base")
        git("tag", "base")
      end

      after { FileUtils.rm_rf(root) }

      it "skips unchanged documents and recompiles changed ones" do
        output_html("doc-one")
        output_html("doc-two")
        write("doc-one.adoc",
              "= One\n:update-records: updates.yaml\n\nChanged body.\n")
        stub_compile_writing_output

        described_class.generate!(repo_dir,
                                  { output_dir: output_dir,
                                    changed_since: "base" })

        expect(Metanorma::Cli::Compiler).to have_received(:compile)
          .with(repo_dir.join("doc-one.adoc").to_s, anything)
        expect(Metanorma::Cli::Compiler).not_to have_received(:compile)
          .with(repo_dir.join("doc-two.adoc").to_s, anything)
        expect(output_dir.join("documents", "doc-one.html").read)
          .to eq("compiled doc-one.adoc")
        expect(output_dir.join("documents", "doc-two.html").read)
          .to eq("existing doc-two")
      end

      it "compiles an unchanged document when its output is missing" do
        output_html("doc-two")
        stub_compile_writing_output

        described_class.generate!(repo_dir,
                                  { output_dir: output_dir,
                                    changed_since: "base" })

        expect(Metanorma::Cli::Compiler).to have_received(:compile)
          .with(repo_dir.join("doc-one.adoc").to_s, anything)
        expect(Metanorma::Cli::Compiler).not_to have_received(:compile)
          .with(repo_dir.join("doc-two.adoc").to_s, anything)
        expect(output_dir.join("documents", "doc-two.html").read)
          .to eq("existing doc-two")
      end

      it "recompiles a document when an included YAML input changes" do
        output_html("doc-one")
        output_html("doc-two")
        write("chrome.yaml", "title: Changed\n")
        stub_compile_writing_output

        described_class.generate!(repo_dir,
                                  { output_dir: output_dir,
                                    changed_since: "base" })

        expect(Metanorma::Cli::Compiler).to have_received(:compile)
          .with(repo_dir.join("doc-two.adoc").to_s, anything)
        expect(Metanorma::Cli::Compiler).not_to have_received(:compile)
          .with(repo_dir.join("doc-one.adoc").to_s, anything)
      end

      it "recompiles a document when its update-records register changes" do
        output_html("doc-one")
        output_html("doc-two")
        write("updates.yaml", "one: [{sequence: 1}]\n")
        stub_compile_writing_output

        described_class.generate!(repo_dir,
                                  { output_dir: output_dir,
                                    changed_since: "base" })

        expect(Metanorma::Cli::Compiler).to have_received(:compile)
          .with(repo_dir.join("doc-one.adoc").to_s, anything)
        expect(Metanorma::Cli::Compiler).not_to have_received(:compile)
          .with(repo_dir.join("doc-two.adoc").to_s, anything)
      end

      it "compiles every document when changed_since is absent" do
        output_html("doc-one")
        output_html("doc-two")
        stub_compile_writing_output

        described_class.generate!(repo_dir, { output_dir: output_dir })

        expect(Metanorma::Cli::Compiler).to have_received(:compile)
          .with(repo_dir.join("doc-one.adoc").to_s, anything)
        expect(Metanorma::Cli::Compiler).to have_received(:compile)
          .with(repo_dir.join("doc-two.adoc").to_s, anything)
      end

      it "raises the collection validation error for an unknown ref" do
        expect do
          described_class.generate!(repo_dir,
                                    { output_dir: output_dir,
                                      changed_since: "no-such-ref" })
        end.to raise_error(ArgumentError, /unknown git ref no-such-ref/)
        expect(Metanorma::Cli::Compiler).not_to have_received(:compile)
      end

      context "when the metanorma gem predates changed_since" do
        before do
          old_parse = Class.new { def self.parse(file) = file }.method(:parse)
          allow(Metanorma::Collection).to receive(:method).and_call_original
          allow(Metanorma::Collection).to receive(:method).with(:parse)
            .and_return(old_parse)
        end

        it "raises the collection validation error" do
          expect do
            described_class.generate!(repo_dir,
                                      { output_dir: output_dir,
                                        changed_since: "base" })
          end.to raise_error(
            Metanorma::Cli::Collection::UnsupportedChangedSinceError,
            /--changed-since needs a metanorma gem/,
          )
          expect(Metanorma::Cli::Compiler).not_to have_received(:compile)
        end
      end
    end

    context "custom site template" do
      context "without manifest file" do
        let(:source_path) { standalone_docs_path }

        let(:expected_base_path) { Pathname.pwd }
        let(:expected_stylesheet_path) do
          expected_base_path.join(stylesheet_path)
        end
        let(:expected_template_path) do
          expected_base_path.join(template_dir)
        end

        let(:stylesheet_path) { "stylesheet-as-option" }
        let(:template_dir) { "template-dir-as-option" }

        it "respects template options and pass it down to relaton" do
          described_class.generate!(
            source_path,
            output_dir: output_directory,
            template_dir: template_dir,
            stylesheet: stylesheet_path,
          )

          expect(Relaton::Cli::XMLConvertor).to have_received(:to_html).with(
            collection_xml_path,
            expected_stylesheet_path,
            expected_template_path,
          )
        end
      end

      context "with manifest file" do
        let(:expected_base_path) { source_path.realpath }
        let(:expected_stylesheet_path) do
          expected_base_path.join(manifest.metanorma.template.stylesheet)
        end
        let(:expected_template_path) do
          expected_base_path.join(manifest.metanorma.template.path)
        end

        it "uses its template configuration" do
          described_class.generate!(
            source_path,
            output_dir: output_directory,
            config: source_path.join("metanorma.yml"),
          )

          expect(Relaton::Cli::XMLConvertor).to have_received(:to_html).with(
            collection_xml_path,
            expected_stylesheet_path,
            expected_template_path,
          )
        end
      end
    end

    it "raise error on fatal errors" do
      fatals = [
        "Fatal error 1",
        "Fatal error 2",
        "Fatal error 3",
      ]

      allow(Metanorma::Cli::Compiler).to receive(:compile).and_return(fatals)
      expect do
        described_class.generate!(
          standalone_docs_path,
          { output_dir: output_directory },
          continue_without_fonts: false,
        )
      end.to raise_error(Metanorma::Cli::Errors::FatalCompilationError)
    end

    context "with XML collection files" do
      it "includes XML files in collection files" do
        # Create a temporary XML file in the source directory
        xml_file = source_path.join("test_collection.xml")
        File.write(xml_file, "<test>XML content</test>")

        # Create a SiteGenerator instance
        generator = described_class.new(source_path,
                                        { output_dir: output_directory })

        # Call the method that selects collection files
        collection_files = generator.send(:select_source_collection_files)

        # Verify that the XML file is included
        expect(collection_files.map(&:to_s)).to include(xml_file.to_s)

        # Clean up
        File.delete(xml_file)
      end

      it "processes XML collection files during site generation" do
        # Create a temporary XML file in the source directory
        xml_file = source_path.join("test_collection.xml")
        allow(File).to receive(:read).and_call_original
        allow(File).to receive(:read).with(xml_file.to_s)
          .and_return("<test>XML content</test>")

        # Modify manifest to include the XML file
        manifest_yaml = <<~YAML
          metanorma:
            source:
              files:
                - test_collection.xml
            collection:
              name: My Collection
              organization: My Organization
            template:
              stylesheet: stylesheet.css
              output_filename: output_filename_template
              template_dir: template_dir
        YAML

        allow(File).to receive(:read).with(manifest_file_path.to_s)
          .and_return(manifest_yaml)

        # Create RSpec spy
        allow(Metanorma::Cli::Collection).to receive(:render)

        # Generate the site
        described_class.generate!(
          source_path,
          {
            output_dir: output_directory,
            config: manifest_file_path,
          },
          continue_without_fonts: false,
        )

        # Verify that Collection.render was called with the XML file
        expect(Metanorma::Cli::Collection).to have_received(:render).with(
          xml_file.to_s,
          compile: { continue_without_fonts: false },
          output_dir: asset_directory,
          site_generate: true,
        )
      end

      it "recognizes XML files as collection files" do
        # Create a temporary XML file
        xml_file = Pathname.new("test.xml")

        # Create a SiteGenerator instance
        generator = described_class.new(source_path,
                                        { output_dir: output_directory })

        # Call the collection_file? method
        result = generator.send(:collection_file?, xml_file)

        # Verify that XML files are recognized as collection files
        expect(result).to be true
      end
    end

    context "with local image references in compiled pages" do
      it "copies the referenced images into the site output" do
        Dir.mktmpdir do |dir|
          source = Pathname.new(dir).join("src")
          FileUtils.mkdir_p(source.join("images"))
          File.write(source.join("images", "fig.png"), "PNG")
          File.write(source.join("document.adoc"), "= Doc")

          allow(Metanorma::Cli::Compiler).to receive(:compile) do |_file, opts|
            File.write(File.join(opts[:output_dir], "document.html"),
                       %(<p><img src="images/fig.png"></p>))
            nil
          end

          output_dir = Pathname.new(dir).join("out")
          described_class.generate!(
            source, { output_dir: output_dir },
            continue_without_fonts: false
          )

          expect(output_dir.join("documents", "images", "fig.png"))
            .to exist
        end
      end
    end
  end

  # metanorma#2140: site generate's change-aware decision uses the complete
  # input closure (document, includes/embeds/globs, update registers, local
  # assets, compile options and toolchain) and copies local images for reused
  # documents as well as compiled ones.
  describe "change-aware builds" do
    let(:root) { Pathname.new(Dir.mktmpdir("site-closure-")).realpath }
    let(:repo_dir) { root.join("repo") }
    let(:output_dir) { root.join("output") }
    let(:png_one) do
      Base64.decode64(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AA" \
        "AAMBAQDJ/pLvAAAAAElFTkSuQmCC",
      )
    end
    let(:png_two) do
      Base64.decode64(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgYPgP" \
        "AAEDAQAIicLsAAAAAElFTkSuQmCC",
      )
    end

    before do
      unless defined?(Metanorma::Collection::InputClosure)
        skip "requires a metanorma gem with " \
             "Metanorma::Collection::InputClosure"
      end
      repo_dir.mkpath
      git("init", "-q")
      write("doc.adoc", <<~ADOC)
        = One
        :docnumber: 1
        :no-isobib:
        :novalid:
        :mn-document-class: generic

        Body.

        image::images/fig.png[Figure]
      ADOC
      write("images/fig.png", png_one, binary: true)
      git("add", ".")
      git("commit", "-q", "-m", "base")
      git("tag", "base")
    end

    after { FileUtils.rm_rf(root) }

    def write(path, content, binary: false)
      file = repo_dir.join(path)
      file.dirname.mkpath
      binary ? File.binwrite(file, content) : File.write(file, content)
      file
    end

    def git(*args)
      _, err, status = Open3.capture3(
        "git", "-C", repo_dir.to_s,
        "-c", "user.name=Spec", "-c", "user.email=spec@example.com",
        "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false", *args
      )
      raise err unless status.success?
    end

    def generate
      described_class.generate!(
        repo_dir,
        { output_dir: output_dir, changed_since: "base" },
        { extensions: "html", novalid: true, agree_to_terms: true,
          install_fonts: false, continue_without_fonts: true,
          base_dir: repo_dir.to_s },
      )
    end

    def html_path
      output_dir.join("documents", "doc.html")
    end

    def output_image
      output_dir.join("documents", "images", "fig.png")
    end

    def plant_output(text)
      html_path.dirname.mkpath
      File.write(html_path, text)
    end

    def stamp_path
      output_dir.join(".metanorma-closure", "doc.adoc.sha256")
    end

    it "copies local images for an unchanged document too" do
      html = %(<p>KEPT</p><img src="images/fig.png">)
      plant_output(html)

      generate

      expect(html_path.read).to eq(html)
      expect(File.binread(output_image)).to eq(png_one)
    end

    it "recompiles when a referenced local asset changes" do
      plant_output(%(<p>KEPT</p><img src="images/fig.png">))
      write("images/fig.png", png_two, binary: true)

      generate

      expect(html_path.read).not_to include("KEPT")
      expect(html_path.read).not_to be_empty
    end

    it "recompiles when the recorded input-closure digest no longer matches" do
      plant_output("<p>KEPT</p>")
      generate
      expect(stamp_path.read.strip).to match(/\A[0-9a-f]{16}\z/)

      File.write(stamp_path, "0000000000000000\n")
      generate

      expect(html_path.read).not_to include("KEPT")
      expect(stamp_path.read.strip).not_to eq("0000000000000000")
    end
  end
end
# rubocop:enable RSpec/ContextWording, RSpec/ExampleLength
# rubocop:enable RSpec/MultipleExpectations
# rubocop:enable RSpec/MultipleMemoizedHelpers, RSpec/NestedGroups
