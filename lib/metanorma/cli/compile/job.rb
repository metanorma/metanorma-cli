# frozen_string_literal: true

require_relative "../compile_options"

module Metanorma
  module Cli
    module Compile
      # One document compile job: the file and the compile options it
      # runs with.
      Job = Data.define(:file, :options) do
        def initialize(file:, options:)
          super(file: file.to_s.freeze,
                options: CompileOptions.from(options))
        end
      end
    end
  end
end
