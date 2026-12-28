# frozen_string_literal: true

module Metanorma
  module Cli
    # Converts a Metanorma XML document forward: to NISO STS (the
    # shared STS engine, neutral profile), to ISO STS (metanorma-iso),
    # to AsciiDoc (typed Standoc document model ->
    # Metanorma::Document::Adoc), or passes the XML through.
    class MetanormaConverter < Converter
      OUTPUT_FORMATS = %w[xml adoc niso iso].freeze
      DEFAULT_OUTPUT_FORMAT = "niso"

      private

      def input_name
        "Metanorma"
      end

      # Both STS profiles emit XML files.
      def output_extension(format)
        %w[niso iso].include?(format) ? "xml" : format
      end

      def render(format)
        case format
        when "xml" then File.read(@inputfile)
        when "adoc" then adoc
        when "niso" then niso
        else iso
        end
      end

      # Metanorma XML -> NISO STS interchange XML, through the shared STS
      # engine with its neutral profile (no publisher overrides).
      def niso
        load_sts_transformer!
        load_iso_document!
        Metanorma::Document::Sts.convert(File.read(@inputfile),
                                         profile: niso_profile)
      end

      # The engine's neutral default profile carries no document-model
      # reader; supplying the flavor root that reads generic Metanorma
      # presentation XML turns it into a runnable NISO interchange
      # profile.
      def niso_profile
        @niso_profile ||= Metanorma::Document::Sts::Profile.new(
          name: :niso,
          reader_class: Metanorma::Iso::Document::Root,
        )
      end

      # Metanorma XML -> ISO STS XML (the ISO profile).
      def iso
        load_iso_document!
        Metanorma::Iso::Sts.convert(File.read(@inputfile))
      end

      # Metanorma XML -> typed Standoc document model -> AsciiDoc.
      def adoc
        load_standoc_document!
        load_adoc_writer!
        root = Metanorma::Standoc::Document::Root.from_xml(
          File.read(@inputfile),
        )
        load_ceradoc!
        Metanorma::Document::Adoc.to_adoc(root)
      end

      def load_iso_document!
        require "metanorma-iso"
      rescue LoadError => e
        raise Error, "STS output requires the metanorma-iso gem: " \
                     "#{e.message}"
      end
    end
  end
end
