# frozen_string_literal: true

module Metanorma
  module Cli
    # Converts NISO/ISO STS XML into Metanorma XML or AsciiDoc through
    # the model-driven STS reverse transformer of metanorma
    # (Metanorma::Document::Sts.reverse: sts-ruby typed Standard ->
    # Metanorma document model).
    class StsConverter < Converter
      OUTPUT_FORMATS = %w[xml adoc].freeze
      DEFAULT_OUTPUT_FORMAT = "xml"

      private

      def input_name
        "STS"
      end

      def render(format)
        format == "adoc" ? adoc : metanorma_xml
      end

      # STS XML -> Metanorma XML (semantic), via the typed Metanorma
      # document model.
      def metanorma_xml
        @metanorma_xml ||= begin
          load_sts_transformer!
          Metanorma::Document::Sts.reverse(File.read(@inputfile))
        end
      end

      # Metanorma XML -> typed Standoc document model -> AsciiDoc.
      def adoc
        load_adoc_writer!
        load_standoc_document!
        root = Metanorma::Standoc::Document::Root.from_xml(metanorma_xml)
        load_ceradoc!
        Metanorma::Document::Adoc.to_adoc(root)
      end
    end
  end
end
