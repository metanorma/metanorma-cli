# frozen_string_literal: true

require "pathname"
require "metanorma/cli/errors"

module Metanorma
  module Cli
    # Compiles one document: validates the input path and hands the engine
    # options to Metanorma::Compile.
    #
    # The CLI options are normalized to the engine's option names and
    # derived values by CompileOptions (the single translation table)
    # before the engine sees them.
    class Compiler
      def initialize(file, options)
        validate_file_path(file)
        @file = file
        @options = engine_options(options)
      end

      def validate_file_path(file)
        path = Pathname.new(file)
        return if path.file?

        reason = path.exist? ? "is not a file" : "does not exist"
        raise Errors::FileNotFoundError,
              "Specified input file '#{file}' #{reason}"
      end

      # The last compile's findings as Precono::Diagnostic records
      # (Metanorma::Compile#diagnostics). Available after #compile, also
      # when the compile aborted on the build gate.
      attr_reader :diagnostics

      # @return [Array<String>]
      def compile
        compile_file
      end

      # @return [Array<String>]
      def self.compile(file, options)
        new(file, options).compile
      end

      # Compile and return the compiler errors together with the compile's
      # Precono diagnostics (Metanorma::Compile#diagnostics).
      # @return [Array(Array<String>, Array<Precono::Diagnostic>)]
      def self.compile_with_diagnostics(file, options)
        compiler = new(file, options)
        errors = compiler.compile
        [errors, compiler.diagnostics]
      end

      private

      attr_reader :file, :options

      # @return [Array<String>]
      def compile_file
        c = ::Metanorma::Compile.new
        begin
          c.compile(file, options.dup)
        ensure
          @diagnostics = compiler_diagnostics(c)
        end
        c.errors
      end

      # The compile's Precono diagnostics; a compile whose build gate
      # aborts still has them (Metanorma::Compile#diagnostics).
      def compiler_diagnostics(compiler)
        return [] unless compiler.respond_to?(:diagnostics)

        Array(compiler.diagnostics)
      rescue StandardError
        []
      end

      def engine_options(options)
        compile_options = if options.is_a?(CompileOptions)
                            options
                          else
                            CompileOptions.from(options)
                          end
        compile_options.to_engine_options
      end
    end
  end
end
