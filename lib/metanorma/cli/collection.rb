require "yaml"
require "date"

module Metanorma
  module Cli
    class Collection
      XML_OPTION_KEYS = %w[coverpage format output_folder].freeze

      attr_reader :file, :options

      def initialize(file, options)
        @file = file
        @options = Cli.with_indifferent_access(options)
        @output_dir = @options.delete(:output_dir)
        @compile_options = @options.delete(:compile)
        @changed_since = @options.delete(:changed_since)
      end

      def self.render(filename, options = {})
        new(filename, options).render
      end

      def render
        validate_manifest!
        extract_options_from_file
        collection_file.render(collection_options.compact)
        self
      end

      def collection_file
        Metanorma::Cli.load_engine!
        @collection_file ||= Metanorma::Collection.parse(file, **parse_options)
      end

      MANIFEST_EXTENSIONS = /\.(ya?ml|xml)$/i
      # Parameter kinds through which parse can take changed_since.
      SPLAT_PARAMS = %i[rest keyrest].freeze
      KEYWORD_PARAMS = %i[key keyreq].freeze
      class UnsupportedChangedSinceError < ArgumentError; end

      def self.validate_changed_since!(ref)
        return unless ref

        Metanorma::Cli.load_engine!
        return if changed_since_supported?

        raise UnsupportedChangedSinceError,
              "--changed-since needs a metanorma gem whose " \
              "Metanorma::Collection.parse accepts changed_since; " \
              "the installed metanorma #{Metanorma::VERSION} does not"
      end

      # Older metanorma gems define parse(file) only, or predate the
      # ChangeSet that carries the git diff semantics.
      def self.changed_since_supported?
        defined?(Metanorma::Collection::ChangeSet) &&
          Metanorma::Collection.method(:parse).parameters.any? do |type, name|
            SPLAT_PARAMS.include?(type) ||
              (KEYWORD_PARAMS.include?(type) && name == :changed_since)
          end
      end
      private_class_method :changed_since_supported?

      private

      # Fail early, with the reason, when the manifest cannot be loaded.
      # Without this a missing or unreadable manifest only surfaced later
      # as an opaque NoMethodError (metanorma-cli#494).
      def validate_manifest!
        path = file.to_s
        unless File.file?(path)
          raise Errors::FileNotFoundError,
                manifest_error(path, "file not found#{render_hint(path)}")
        end
        unless MANIFEST_EXTENSIONS.match?(path)
          raise Errors::CollectionManifestError,
                manifest_error(path, "expected a .yml, .yaml or .xml file")
        end
        validate_yaml_manifest!(path) if /\.ya?ml$/i.match?(path)
      end

      def validate_yaml_manifest!(path)
        yaml = YAML.safe_load_file(path, permitted_classes: [Date],
                                         aliases: true)
        return if yaml.is_a?(Hash)

        got = yaml.nil? ? "an empty document" : yaml.class
        raise Errors::CollectionManifestError,
              manifest_error(path, "expected a YAML mapping, got #{got}")
      rescue Psych::Exception => e
        raise Errors::CollectionManifestError, manifest_error(path, e.message)
      end

      def manifest_error(path, reason)
        "cannot load collection manifest #{path}: #{reason}"
      end

      # `metanorma collection render x.yml` passes "render" as the manifest.
      def render_hint(path)
        return "" unless path == "render"

        " (the manifest path comes straight after `collection`: " \
          "metanorma collection collection.yml)"
      end

      # Change-aware build (#495): the metanorma gem skips unchanged
      # documents when given the git ref. Passed only when set, so a normal
      # build calls the gem exactly as before. --no-valid reaches the
      # collection too, so manifest document compiles honour it.
      def parse_options
        options = {}
        if @changed_since
          self.class.validate_changed_since!(@changed_since)
          options[:changed_since] = @changed_since
        end
        options[:novalid] = true if no_valid_compile?
        options
      end

      def no_valid_compile?
        return false unless @compile_options

        @compile_options[:novalid] || @compile_options[:no_valid] ||
          @compile_options["novalid"] || @compile_options["no_valid"]
      end

      def source_folder
        @source_folder ||= Pathname.new(file).realpath.parent
      end

      def collection_options
        @collection_options ||= {
          compile: @compile_options,
          output_folder: build_output_folder,
          coverpage: options.fetch(:coverpage, nil),
          format: collection_output_formats(options.fetch(:format, "")),
          site_generate: options["site_generate"],
        }
      end

      def build_output_folder
        output_folder = options.fetch(:output_folder, nil)

        if output_folder && @output_dir
          @output_dir.join(output_folder)
        elsif output_folder
          Pathname.new(output_folder)
        else
          source_folder
        end
      end

      def collection_output_formats(formats)
        if formats.is_a?(String)
          formats = formats.split(",")
        end

        (formats || []).map { |extension| extension.strip.to_sym }
      end

      def extract_options_from_file
        yaml_file = options_file_content
        old = @options.dup
        # `--help` and invocation without a parsable options file reach
        # this with yaml_file nil; the option keys are simply absent then.
        options_from_file = yaml_file&.slice("coverpage", "format",
                                             "output_folder") || {}
        @options = Cli.with_indifferent_access(options_from_file)
        @options.merge!(old)
      end

      def options_file_content
        if /\.ya?ml$/.match?(file.to_s)
          YAML.safe_load_file(file.to_s, permitted_classes: [Date],
                                         aliases: true)
        elsif /\.xml$/.match?(file.to_s)
          xml_extract_options_from_file
        end
      end

      def xml_extract_options_from_file
        require "moxml"
        content = File.read(file.to_s, encoding: "UTF-8")
        xml = Moxml.parse(content, strict: false)
        XML_OPTION_KEYS.to_h do |key|
          [key, xml.at("//#{key}")&.text&.strip]
        end.compact
      end
    end
  end
end
