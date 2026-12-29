# frozen_string_literal: true

require "metanorma/cli/compiler"
require "metanorma/cli/generator"
require "metanorma/cli/collection"
require "metanorma/cli/git_template"
require "metanorma/cli/thor_with_config"
require "metanorma/cli/commands/config"
require "metanorma/cli/commands/template_repo"
require "metanorma/cli/commands/site"
require "metanorma/cli/commands/diff"
require "metanorma/cli/commands/changes"
require "metanorma/cli/commands/amendments"
require "metanorma/release/cli"
require "nokogiri"
require "metanorma/cli/converter"
require "metanorma/cli/rfc_converter"
require "metanorma/cli/sts_converter"
require "metanorma/cli/metanorma_converter"
require_relative "flavor"

module Metanorma
  module Cli
    class Command < ThorWithConfig
      INPUT_CONVERTERS = {
        "rfc" => RfcConverter,
        "sts" => StsConverter,
        "metanorma" => MetanormaConverter,
      }.freeze

      # XML root element -> input format, for --input_format omitted.
      INPUT_FORMATS_BY_ROOT = {
        "rfc" => "rfc",
        "standard" => "sts",
        "metanorma" => "metanorma",
      }.freeze

      class_option :progress, aliases: "-s", type: :boolean, default: false,
                              desc: "Show progress for long running tasks " \
                                    "(like download)"

      desc "new NAME", "Create new Metanorma document"
      option :type, aliases: "-t", required: true, desc: "Document type"
      option :doctype, aliases: "-d", required: true, desc: "Metanorma doctype"
      option :overwrite, aliases: "-y", type: :boolean,
                         desc: "Overwrite existing document"
      option :template, aliases: "-l",
                        desc: "Git hosted remote or local FS template skeleton"

      def new(name)
        create_new_document(name, options)
      end

      desc "compile FILENAME", "Compile to a metanorma document"
      long_desc <<~DESC
        Compile FILENAME to the output formats of its flavor.

        Example: metanorma compile -t itu -x json document.adoc

        Pass --file-list PATH to compile the documents listed in PATH
        (one path per line) instead of FILENAME.

        --diagnostics-jsonl FILE writes the compile's Precono diagnostics
        as JSON Lines (one Precono::Diagnostic JSON object per line).
        --log-jsonl FILE turns the Precono log channels on and writes
        their Precono::LogEvent records as JSON Lines; --log-level sets
        the minimum level (default: info).

        Run `metanorma list-doctypes` to see the formats each type supports.
      DESC
      option :type, aliases: "-t", desc: "Type of standard to generate"
      option :extensions, aliases: "-x", type: :string,
                          desc: "Type of extension to generate per type"
      option :format, aliases: "-f", default: :asciidoc,
                      desc: "Format of source file: eg. asciidoc"
      option :file_list, type: :string,
                         desc: "Compile the documents listed in this file " \
                               "(one path per line; blank lines and # " \
                               "comments are ignored) instead of FILENAME"
      option :require, aliases: "-r", desc: "Require LIBRARY prior to execution"
      option :wrapper, aliases: "-w", type: :boolean,
                       desc: "Create wrapper folder for HTML output"
      option :asciimath, aliases: "-a", type: :boolean,
                         desc: "Keep Asciimath in XML output instead of " \
                               "converting it to MathM"
      option :datauriimage, aliases: "-d", type: :boolean,
                            desc: "Encode HTML output images as data URIs"
      option :relaton, aliases: "-R",
                       desc: "Export Relaton XML for document to nominated " \
                             "filename"
      option :extract, aliases: "-e",
                       desc: "Export sourcecode fragments from this document " \
                             "to nominated directory"
      option :version, aliases: "-v",
                       desc: "Print version of code (accompanied with -t)"
      option :log_messages, aliases: "-L",
                            desc: "Display available log messages " \
                                  "(accompanied with -t)"
      option :output_dir, aliases: "-o",
                          desc: "Directory to save compiled files"
      option :strict, aliases: "-S", type: :boolean,
                      desc: "Strict compilation: abort if there are any errors"
      option :no_valid, type: :boolean, default: false,
                        desc: "Skip document validation"
      option :agree_to_terms,
             type: :boolean,
             desc: "Agree / Disagree with all third-party licensing terms " \
                   "presented (WARNING: do know what you are agreeing with!)"
      option :install_fonts, type: :boolean, default: true,
                             desc: "Install required fonts"
      option :continue_without_fonts,
             type: :boolean,
             desc: "Continue processing even when fonts are missing"
      option :base_dir,
             desc: "Anchor AsciiDoc asset resolution and the include " \
                   "jail at this directory (default: the working " \
                   "directory; set it when compiling from elsewhere or " \
                   "when the collection lane declares base-dir)"
      option :diagnostics_jsonl,
             desc: "Write the compile's Precono diagnostics as JSON " \
                   "Lines (one Precono::Diagnostic per line) to FILE"
      option :log_jsonl,
             desc: "Turn the Precono log channels on and write their " \
                   "Precono::LogEvent records as JSON Lines to FILE"
      option :log_level,
             desc: "Minimum Precono log level for --log-jsonl: trace, " \
                   "debug, info, warn, error or fatal (default: info)"

      # rubocop:disable Metrics/PerceivedComplexity
      # rubocop:disable Metrics/AbcSize
      def compile(file_name = nil)
        if options[:version]
          invoke(:version, [], type: options[:type], format: options[:format])

        elsif options[:log_messages]
          invoke(:log_messages, [], type: options[:type], agree_to_terms: true)

        elsif file_name || options[:file_list]
          compile_documents(compile_corpus(file_name))

        else
          compile_without_input
        end
      end
      # rubocop:enable Metrics/AbcSize
      # rubocop:enable Metrics/PerceivedComplexity

      desc "collection FILENAME", "Render HTML pages from XML/YAML colection"
      option :format, aliases: "-x", type: :string, desc: "Formats to generate"
      option :output_folder, aliases: "-w",
                             desc: "Directory to save compiled files"
      option :coverpage, aliases: "-c", desc: "Liquid template"
      option :agree_to_terms,
             type: :boolean,
             desc: "Agree / Disagree with all third-party licensing terms " \
                   "presented (WARNING: do know what you are agreeing with!)"
      option :install_fonts, type: :boolean, default: true,
                             desc: "Install required fonts"
      option :continue_without_fonts,
             type: :boolean,
             desc: "Continue processing even when fonts are missing"
      option :strict, aliases: "-S", type: :boolean,
                      desc: "Strict compilation: abort if there are any errors"
      option :no_valid, type: :boolean, default: false,
                        desc: "Skip document validation"
      option :changed_since, type: :string,
                             desc: "Git ref: rebuild only the documents " \
                                   "whose sources changed since it, keeping " \
                                   "the existing output of the others"

      COLLECTION_ACTIONS = %w[validate plan build].freeze
      HELP_SWITCHES = %w[-h --help -?].freeze

      def collection(*args)
        filename = args.first

        if COLLECTION_ACTIONS.include?(filename)
          run_document_collection(args)
        elsif HELP_SWITCHES.include?(filename)
          help("collection")
        elsif filename
          coll_options = options.dup
          coll_options[:compile] = filter_compile_options(coll_options)
          Metanorma::Cli::Collection.render(filename, coll_options)
        else
          UI.say("Need to specify a file to process")
        end
      rescue ArgumentError => e
        UI.say e.message
      end

      desc "convert FILENAME", "Convert between Metanorma, STS and RFC XML"
      option :output_format,
             type: :string,
             desc: "Output format: xml|adoc|iso|niso (sts/rfc input: " \
                   "xml|adoc; metanorma input: xml|adoc|niso|iso; " \
                   "default: xml for sts/rfc, niso for metanorma)"
      option :output_file, type: :string, desc: "Output file"
      option :imagesdir,
             type: :string,
             desc: "Rejected: unsupported on the model transformer"
      option :input_format,
             type: :string,
             desc: "Input format: metanorma|sts|rfc (default: " \
                   "detected from the XML root element)"
      option :debug, type: :boolean, desc: "Enable debug output"
      option :sts_type,
             type: :string,
             desc: "Rejected: unsupported on the model transformer"
      option :check_type, type: :string,
                          desc: "Rejected: unsupported on the model " \
                                "transformer"
      option :xsl_file, type: :string,
                        desc: "Rejected: unsupported on the model " \
                              "transformer"
      option :split_bibdata,
             type: :boolean,
             desc: "Rejected: unsupported on the model transformer"
      option :semantic,
             type: :boolean,
             desc: "Rejected: unsupported on the model transformer"

      def convert(inputfile)
        converter_for(inputfile).new(inputfile, options).convert
      rescue Converter::Error => e
        UI.say e.message
      end

      desc "diff FILE1 FILE2", "Semantic diff of two Metanorma XML documents"
      option :format, type: :string, default: "text",
                      desc: "Output format: text or json"
      option :profile, type: :string,
                       desc: "canon configuration profile (built-in name " \
                             "or YAML path; default: metanorma)"
      option :match_profile, type: :string,
                             desc: "canon match profile override, e.g. " \
                                   "strict or spec_friendly"
      option :show_diffs, type: :string,
                          desc: "Which differences to show: " \
                                "all|normative|informative"
      option :context_lines, type: :numeric,
                             desc: "Context lines around each difference"
      option :color, type: :boolean, default: true,
                     desc: "Colorise the text report"
      option :input_format, type: :string,
                            desc: "Input format override: xml|html|json|yaml " \
                                  "(default: by file extension)"

      def diff(file1, file2)
        status = Commands::Diff.new(file1, file2, options).run
        exit(status) unless status.zero?
      end

      desc "changes FROM [TO]",
           "Report the update units changed between two git refs " \
           "(loose-leaf publications)"
      option :units_dir, type: :string, default: "sections",
                         desc: "Folder whose subfolders are the update units"
      option :register, type: :string, default: "updates.yaml",
                        desc: "Amendment register file name in each unit"
      option :manifest, type: :string,
                        desc: "Collection manifest: also list the documents " \
                              "to rebuild"
      option :format, type: :string, default: "text",
                      desc: "Output format: text, yaml or json"
      option :language, type: :string, default: "en",
                        desc: "Language of record summaries in text output"
      option :repo, type: :string, default: ".",
                    desc: "Git repository holding the publication sources"

      def changes(from, to = nil)
        status = Commands::Changes.new(from, to, options).run
        exit(status) unless status.zero?
      end

      desc "amendments REF --upto N [--since M]",
           "Publication state at amendment N, folded from the amendment " \
           "registers at REF (states older than the git tags)"
      option :upto, type: :string, required: true,
                    desc: "Amendment number of the state (0 = base)"
      option :since, type: :string,
                     desc: "Earlier amendment number: report only what " \
                           "changed after it"
      option :units_dir, type: :string, default: "sections",
                         desc: "Folder whose subfolders are the update units"
      option :register, type: :string, default: "updates.yaml",
                        desc: "Amendment register file name in each unit"
      option :format, type: :string, default: "text",
                      desc: "Output format: text, yaml or json"
      option :language, type: :string, default: "en",
                        desc: "Language of record summaries in text output"
      option :repo, type: :string, default: ".",
                    desc: "Git repository holding the publication sources"

      def amendments(ref)
        status = Commands::Amendments.new(ref, options).run
        exit(status) unless status.zero?
      end

      desc "version", "Version of the code"
      option :type, aliases: "-t", required: false,
                    desc: "Type of standard to generate"
      option :format, aliases: "-f", default: :asciidoc,
                      desc: "Format of source file: eg. asciidoc"

      def version
        Metanorma::Cli.load_flavors
        backend_version(options[:type]) || supported_backends
        options[:type] or dependencies_versions
      rescue NameError => e
        UI.say(e)
      end

      desc "log_messages", "Display available log messages for a standard type"
      option :type, aliases: "-t", required: false,
                    desc: "Type of standard to generate"

      def log_messages
        if options[:type]
          Metanorma::Cli.load_flavors
          messages = ::Metanorma::Compile.new.extract_log_messages(options[:type])
          UI.say(messages)
        else
          UI.say("Please specify a standard type with -t option")
        end
      rescue NameError => e
        UI.say(e)
      end

      desc "list-extensions", "List supported extensions"
      def list_extensions(type = nil)
        single_type_extensions(type) || all_type_extensions
      end

      desc "list-doctypes", "List supported doctypes"
      def list_doctypes(type = nil)
        print_doctypes_table(type)
      end

      desc "export-config", "Export flvor configuration"
      def export_config(type = nil)
        export_config_flavor(type)
      end

      desc "template-repo", "Manage metanorma templates repository"
      subcommand :template_repo, Metanorma::Cli::Commands::TemplateRepo

      desc "site", "Manage site for metanorma collections"
      subcommand :site, Metanorma::Cli::Commands::Site

      desc "release SUBCOMMAND ...", "Document registry commands (metanorma-release)"
      subcommand :release, Metanorma::Release::CLI

      desc "config", "Manage configuration file"
      subcommand :config, Metanorma::Cli::Commands::Config

      private

      # `metanorma collection validate|plan|build` runs the config-driven
      # collection pipeline in the consolidated metanorma gem; a bare
      # `metanorma collection FILE` keeps the legacy manifest rendering.
      def run_document_collection(args)
        cli = document_collection_cli(args.first)
        status = cli.run(document_collection_argv(args))
        exit(status) unless status.zero?
      rescue StandardError => e
        UI.say("Error: #{e.message}")
        exit(1)
      end

      def document_collection_cli(action)
        require "metanorma/document"
        Metanorma::Document::CLI
      rescue LoadError, NameError
        UI.say("Error: `metanorma collection #{action}` needs " \
               "Metanorma::Document::CLI from the metanorma gem, which the " \
               "installed metanorma gem does not provide")
        exit(1)
      end

      def document_collection_argv(args)
        if args.drop(1).any? { |arg| HELP_SWITCHES.include?(arg) }
          ["collection", "--help"]
        else
          ["collection", *args]
        end
      end

      def self.exit_on_failure?
        true
      end

      private

      def converter_for(inputfile)
        format = input_format(inputfile)
        INPUT_CONVERTERS.fetch(format) do
          raise Converter::Error,
                "Unknown input format: #{options[:input_format]} " \
                "(supported: #{INPUT_CONVERTERS.keys.join(', ')})"
        end
      end

      # --input_format when given; else the input format implied by the
      # XML root element (the retired XSLT converter auto-detected too).
      def input_format(inputfile)
        given = options[:input_format].to_s.strip.downcase
        given.empty? ? detect_input_format(inputfile) : given
      end

      def detect_input_format(inputfile)
        root = Nokogiri::XML(File.read(inputfile)).root
        format = INPUT_FORMATS_BY_ROOT[root&.name]
        return format if format

        raise Converter::Error,
              "Cannot detect the input format of #{inputfile} " \
              "(root element: #{root&.name || 'none'}); " \
              "pass --input_format #{INPUT_CONVERTERS.keys.join('|')}"
      end
    end
  end
end
