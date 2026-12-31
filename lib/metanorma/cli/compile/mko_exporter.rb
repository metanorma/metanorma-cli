# frozen_string_literal: true

require_relative "../errors"

module Metanorma
  module Cli
    module Compile
      # --extensions parsing for the MKO exporter: MKO output requires the
      # exporter bundled in the metanorma gem.
      module MkoExporter
        module_function

        def check!(extensions)
          return unless requested?(extensions)
          return if available?

          raise Errors::MkoExporterError,
                "MKO output requires the MKO exporter bundled in " \
                "the metanorma gem"
        end

        def requested?(extensions)
          list(extensions).any? { |extension| extension.casecmp?("mko") }
        end

        # MKO (metanorma/mko) ships inside the consolidated metanorma gem:
        # the exporter is the Metanorma::Mko module (metanorma/mko and
        # metanorma/mko/model), not a separate metanorma-mko gem.
        def available?
          Kernel.require "metanorma"
          Kernel.require "metanorma/mko"
          Kernel.require "metanorma/mko/model"
          defined?(Metanorma::Mko) && Metanorma::Mko.respond_to?(:export)
        rescue LoadError, StandardError
          false
        end

        def list(extensions)
          return [] if extensions.nil?

          items =
            extensions.is_a?(Array) ? extensions : extensions.to_s.split(",")
          items.map { |item| item.to_s.strip }.reject(&:empty?)
        end
      end
    end
  end
end
