module Metanorma
  module Cli
    module Errors
      class DuplicateTemplateError < StandardError; end

      class FileNotFoundError < StandardError; end

      # A compile file list (--file-list) that lists no documents.
      class EmptyFileListError < StandardError; end

      class InvalidManifestFileError < StandardError; end

      # A collection manifest that exists but cannot be read as one.
      class CollectionManifestError < StandardError; end

      # Mutually exclusive or malformed CLI arguments (e.g. a --file-list
      # next to a positional FILENAME).
      class InvalidArgumentsError < StandardError; end

      # MKO output requested but the metanorma gem has no MKO exporter.
      class MkoExporterError < StandardError; end

      # A compile returned errors; the CLI reports them and exits 1.
      class CompilationError < StandardError
        attr_reader :errors

        def initialize(errors)
          @errors = Array(errors)
          super(@errors.join("\n"))
        end
      end

      class FatalCompilationError < StandardError
        attr_reader :fatals

        def initialize(fatals)
          super()
          @fatals = fatals
        end

        def message
          <<~MSG
            Fatal compilation error(s):
            #{fatals.map { |f| "- #{f}" }.join("\n")}

            Look at error.log for more details
          MSG
        end
      end
    end
  end
end
