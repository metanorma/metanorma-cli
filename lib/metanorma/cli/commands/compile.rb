# frozen_string_literal: true

require "pathname"
require_relative "../compile_options"
require_relative "../errors"
require_relative "../file_list"

module Metanorma
  module Cli
    module Commands
      # The `metanorma compile` action: resolves the document corpus
      # (FILENAME / wildcard / --file-list) and runs it through the one
      # Compile::Runner.
      class Compile
        def initialize(options)
          @options = CompileOptions.from(options)
        end

        # @return [Array<Compile::Result>]
        def run(file_name = nil)
          Metanorma::Cli::Compile::Runner.new(@options).run(corpus(file_name))
        end

        private

        # The documents of this run: the ones a --file-list declares, or
        # the FILENAME argument (itself possibly a quoted glob).
        def corpus(file_name)
          return file_list_documents(file_name) if @options[:file_list]

          select_wildcard_documents(file_name) || [file_name]
        end

        def select_wildcard_documents(filename)
          return unless filename.to_s.include?("*")

          Dir.glob(Pathname.new(filename))
        end

        # --file-list: compile exactly the documents the list declares. A
        # positional FILENAME next to the list is a mistake rather than a
        # merge - the list is the whole corpus of this run.
        def file_list_documents(file_name)
          if file_name
            raise Errors::InvalidArgumentsError,
                  "Specify either --file-list or a FILENAME, not both"
          end
          FileList.read(@options[:file_list])
        end
      end
    end
  end
end
