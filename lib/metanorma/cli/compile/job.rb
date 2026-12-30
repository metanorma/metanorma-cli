# frozen_string_literal: true

module Metanorma
  module Cli
    module Compile
      # One document to compile: its path and the engine options
      # (CompileOptions#to_engine_options) it is compiled with.
      Job = Data.define(:file, :options) do
        def initialize(file:, options:)
          super(file: file.to_s, options: options)
        end
      end
    end
  end
end
