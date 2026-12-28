# frozen_string_literal: true

module Metanorma
  module Cli
    # Shared plumbing for the model-driven `metanorma convert` paths:
    # output naming, output-format validation, rejection of the options
    # only the retired XSLT converter understood, and the lazy requires
    # for the optional transformer gems.
    class Converter
      # Raised when the conversion cannot run: unsupported output
      # format, unsupported option, or a missing dependency.
      class Error < StandardError; end

      # Options the retired XSLT converter accepted: the model
      # transformers have no equivalent switch, so passing one is an
      # explicit error rather than a silent no-op.
      UNSUPPORTED_OPTIONS = {
        sts_type: "type of standard to generate",
        xsl_file: "custom XSLT stylesheet",
        check_type: "XSD/DTD check",
        imagesdir: "images folder",
        split_bibdata: "Metanorma AsciiDoc + Relaton XML split",
        semantic: "semantic XML toggle",
      }.freeze

      def initialize(inputfile, options = {})
        @inputfile = inputfile
        @options = options
      end

      # Writes the converted document and returns the output path.
      def convert
        format = output_format
        reject_unsupported_options!
        path = output_path(format)
        File.write(path, render(format))
        path
      end

      private

      def render(_format)
        raise NotImplementedError
      end

      # Subclass label used in error messages ("RFC", "STS",
      # "Metanorma").
      def input_name
        raise NotImplementedError
      end

      def output_format
        allowed = self.class::OUTPUT_FORMATS
        default = self.class::DEFAULT_OUTPUT_FORMAT
        format = (@options[:output_format] || default).to_s.downcase
        return format if allowed.include?(format)

        raise Error, "Unsupported output format for #{input_name} input: " \
                     "#{@options[:output_format]} " \
                     "(supported: #{allowed.join(', ')})"
      end

      def reject_unsupported_options!
        given = UNSUPPORTED_OPTIONS.keys.select { |name| given?(name) }
        return if given.empty?

        raise Error, "Unsupported option(s) for #{input_name} input on the " \
                     "model transformer: " \
                     "#{given.map { |name| "--#{name}" }.join(', ')}"
      end

      def given?(name)
        value = @options[name]
        !value.nil? && value != false && value.to_s != ""
      end

      # --output_file when given, else the input path with its extension
      # replaced by the output format's extension. A default that would
      # overwrite the input file gains a ".metanorma" infix.
      def output_path(format)
        given = @options[:output_file]
        return given.to_s unless given.nil? || given.to_s.empty?

        ext = File.extname(@inputfile)
        stem = @inputfile.delete_suffix(ext)
        candidate = "#{stem}.#{output_extension(format)}"
        return candidate unless File.expand_path(candidate) ==
          File.expand_path(@inputfile)

        "#{stem}.metanorma.#{output_extension(format)}"
      end

      def output_extension(format)
        format
      end

      def load_sts_transformer!
        require "metanorma/document/sts"
      rescue LoadError => e
        raise Error, "STS conversion requires Metanorma::Document::Sts " \
                     "(metanorma >= 3.6.18): #{e.message}"
      end

      def load_standoc_document!
        require "metanorma/standoc/document"
      rescue LoadError => e
        raise Error, "Metanorma XML parsing requires the Standoc document " \
                     "model (metanorma >= 3.6.18): #{e.message}"
      end

      def load_adoc_writer!
        require "metanorma/document/adoc"
      rescue LoadError => e
        raise Error, "AsciiDoc output requires Metanorma::Document::Adoc " \
                     "(metanorma >= 3.6.18): #{e.message}"
      end

      def load_ceradoc!
        require "ceradoc"
      rescue LoadError => e
        raise Error, "AsciiDoc output requires the ceradoc gem: " \
                     "#{e.message}"
      end
    end
  end
end
