# frozen_string_literal: true

module Metanorma
  module Cli
    # Converts RFC XML v3 into Metanorma XML or AsciiDoc through the
    # model-driven transformer of metanorma-ietf (Rfcxml::V3::Rfc ->
    # Metanorma IETF document model).
    class RfcConverter < Converter
      OUTPUT_FORMATS = %w[xml adoc].freeze
      DEFAULT_OUTPUT_FORMAT = "xml"

      private

      def input_name
        "RFC"
      end

      def render(format)
        format == "adoc" ? adoc : metanorma_xml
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
      def adoc
        load_adoc_writer!
        root = Metanorma::Ietf::Transformer.parse_semantic(metanorma_xml)
        load_ceradoc!
        Metanorma::Document::Adoc.to_adoc(root)
      end

      def load_transformer!
        require "metanorma-ietf"
      rescue LoadError => e
        raise Error, "RFC conversion requires the metanorma-ietf gem: " \
                     "#{e.message}"
      end
    end
  end
end
