# frozen_string_literal: true

module Metanorma
  module Cli
    module Compile
      # The outcome of compiling one job: its path, the compile's errors and
      # its Precono diagnostic records.
      Result = Data.define(:file, :errors, :diagnostics) do
        def initialize(file:, errors: [], diagnostics: [])
          super(file: file.to_s, errors: Array(errors),
                diagnostics: Array(diagnostics))
        end

        def failed?
          !errors.empty?
        end
      end
    end
  end
end
