# frozen_string_literal: true

module Metanorma
  module Cli
    module Compile
      # One document compile's outcome: the compiler errors and the
      # compile's Precono diagnostics.
      Result = Data.define(:file, :errors, :diagnostics) do
        def initialize(file:, errors: [], diagnostics: [])
          super(file: file.to_s.freeze,
                errors: Array(errors).freeze,
                diagnostics: Array(diagnostics).freeze)
        end

        def ok?
          errors.empty?
        end

        # The shape the progress renderers summarise.
        def to_summary
          { file: file, errors: errors }
        end
      end
    end
  end
end
