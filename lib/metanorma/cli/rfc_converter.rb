# frozen_string_literal: true

module Metanorma
  module Cli
    # Converts RFC XML v3 into Metanorma XML or AsciiDoc through the
    # model-driven transformer of metanorma-ietf (Rfcxml::V3::Rfc ->
    # Metanorma IETF document model), in place of the mnconvert XSLT
    # path for RFC input.
    class RfcConverter
      # Raised when the conversion cannot run: unsupported output format
      # or a missing optional dependency.
      class Error < StandardError; end

      OUTPUT_FORMATS = %w[xml adoc].freeze
      DEFAULT_OUTPUT_FORMAT = "xml"

      def initialize(inputfile, options = {})
        @inputfile = inputfile
        @options = options
      end

      # Writes the converted document and returns the output path.
      def convert
        format = output_format
        text = format == "adoc" ? adoc : metanorma_xml
        path = output_path(format)
        File.write(path, text)
        path
      end

      private

      def output_format
        format = (@options[:output_format] || DEFAULT_OUTPUT_FORMAT)
          .to_s.downcase
        return format if OUTPUT_FORMATS.include?(format)

        raise Error, "Unsupported output format for RFC input: " \
                     "#{@options[:output_format]} " \
                     "(supported: #{OUTPUT_FORMATS.join(', ')})"
      end

      # RFC XML v3 -> Metanorma XML (semantic), via metanorma-ietf.
      def metanorma_xml
        @metanorma_xml ||= begin
          load_transformer!
          Metanorma::Ietf::Transformer.convert(File.read(@inputfile),
                                               direction: :reverse)
        end
      end

      # Metanorma XML -> typed IETF document model -> AsciiDoc.
      #
      # The produced XML is parsed into the typed IETF document model
      # root. Metanorma::Document::Adoc resolves its sections container
      # by exact class name and knows only the base Standoc container, so
      # the IETF root's IetfSections subclass would drop the whole
      # document body; the bridge receives the same document parsed as
      # the base Standoc root.
      def adoc
        load_adoc_writer!
        root = Metanorma::Ietf::Transformer.parse_semantic(metanorma_xml)
        load_ceradoc!
        Metanorma::Document::Adoc.to_adoc(standoc_adoc_root(root))
      end

      def standoc_adoc_root(ietf_root)
        stripped = ietf_root.to_xml.gsub(
          %r{\sxmlns="https?://www\.metanorma\.org/ns/[^"]*"}, ""
        )
        Metanorma::Standoc::Document::Root.from_xml(stripped)
      end

      def load_transformer!
        require "metanorma-ietf"
      rescue LoadError => e
        raise Error, "RFC conversion requires the metanorma-ietf gem: " \
                     "#{e.message}"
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

      # --output_file when given, else the mnconvert default naming: the
      # input path with its extension replaced by the output format. A
      # default that would overwrite the input file gains a
      # ".metanorma" infix.
      def output_path(format)
        given = @options[:output_file]
        return given.to_s unless given.nil? || given.to_s.empty?

        ext = File.extname(@inputfile)
        stem = @inputfile.delete_suffix(ext)
        candidate = "#{stem}.#{format}"
        return candidate unless File.expand_path(candidate) ==
          File.expand_path(@inputfile)

        "#{stem}.metanorma.#{format}"
      end
    end
  end
end
