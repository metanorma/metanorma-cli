require "pathname"
require "metanorma/cli/errors"
require "metanorma/cli/compile_options"

module Metanorma
  module Cli
    class Compiler
      def initialize(file, options)
        validate_file_path(file)
        @file = file
        @options = CompileOptions.from(options)
      end

      def validate_file_path(file)
        path = Pathname.new(file)
        # Check if provided file path exists
        unless path.exist?
          raise ::Metanorma::Cli::Errors::FileNotFoundError.new(
            "Specified input file '#{file}' does not exist",
          )
        end

        # Check if provided file is really a file
        unless path.file?
          raise ::Metanorma::Cli::Errors::FileNotFoundError.new(
            "Specified input file '#{file}' is not a file",
          )
        end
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
        require "metanorma"
        c = ::Metanorma::Compile.new
        begin
          c.compile(file, options.to_engine_options)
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
    end
  end
end
