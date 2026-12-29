require "pathname"
require "metanorma/cli/errors"

module Metanorma
  module Cli
    class Compiler
      def initialize(file, options)
        validate_file_path(file)
        @file = file
        @options = options
        normalize_special_options
      end

      def validate_file_path(file)
        path = Pathname.new(file)
        # Check if provided file path exists
        unless path.exist?
          raise ::Metanorma::Cli::Errors::FileNotFoundError.new(
            "Specified input file '#{file}' does not exist",
          )
        end

        # Check if provided file is really a file
        unless path.file?
          raise ::Metanorma::Cli::Errors::FileNotFoundError.new(
            "Specified input file '#{file}' is not a file",
          )
        end
      end

      # The last compile's findings as Precono::Diagnostic records
      # (Metanorma::Compile#diagnostics). Available after #compile, also
      # when the compile aborted on the build gate.
      attr_reader :diagnostics

      # @return [Array<String>]
      def compile
        compile_file
      end

      # @return [Array<String>]
      def self.compile(file, options)
        new(file, options).compile
      end

      # Compile and return the compiler errors together with the compile's
      # Precono diagnostics (Metanorma::Compile#diagnostics).
      # @return [Array(Array<String>, Array<Precono::Diagnostic>)]
      def self.compile_with_diagnostics(file, options)
        compiler = new(file, options)
        errors = compiler.compile
        [errors, compiler.diagnostics]
      end

      # CLI switches that drive the CLI's own output (--diagnostics-jsonl,
      # --log-jsonl, --log-level) and are not metanorma compile options.
      CLI_ONLY_OPTIONS = %i[diagnostics_jsonl log_jsonl log_level].freeze

      private

      attr_reader :file, :options, :extract, :extensions

      # @return [Array<String>]
      def compile_file
        c = Compile.new
        begin
          c.compile(file, serialize_options)
        ensure
          @diagnostics = compiler_diagnostics(c)
        end
        c.errors
      end

      # The compile's Precono diagnostics; a compile whose build gate
      # aborts still has them (Metanorma::Compile#diagnostics).
      def compiler_diagnostics(compiler)
        return [] unless compiler.respond_to?(:diagnostics)

        Array(compiler.diagnostics)
      rescue StandardError
        []
      end

      # metanorma's compile option is `novalid`; the CLI spells the switch
      # --no-valid.
      def serialize_options
        serialize(options.merge(customize_options).merge(base_dir_option))
          .tap { |opts| opts[:novalid] = opts.delete(:no_valid) if opts.key?(:no_valid) }
      end

      # Anchor AsciiDoc asset resolution and the include jail at the
      # working directory - Asciidoctor's own default, and the pre-#489
      # behavior - so compiles from a repository root keep resolving
      # includes that reach above the document's directory
      # (metanorma-cli#490; 656 of iso-10303's 658 document.adoc files
      # include ../../templates/...). An explicit --base-dir anchors the
      # jail where the caller wants it: the collection lane declares
      # `base-dir: collection` there.
      def base_dir_option
        { base_dir: options[:base_dir] || Dir.pwd }
      end

      def customize_options
        extract_option.merge(extension_option)
      end

      def extract_option
        Hash.new.tap do |hash|
          hash[:extract] = extract[0]
          hash[:extract_type] =
            extract.empty? ? [] : extract.map(&:to_sym)
        end
      end

      def extension_option
        extensions.empty? ? {} : { extension_keys: extensions.map(&:to_sym) }
      end

      def serialize(options)
        Hash.new.tap do |hash|
          options.each do |key, value|
            sym = key.to_sym
            next if CLI_ONLY_OPTIONS.include?(sym)

            hash[sym] = value unless value.nil?
          end
        end
      end

      def normalize_special_options
        @extract = (options.delete(:extract) || "").split(",")
        @extensions = (options.delete(:extensions) || "").split(",")
        options[:require] = [options[:require]] if options[:require]
      end
    end
  end
end
