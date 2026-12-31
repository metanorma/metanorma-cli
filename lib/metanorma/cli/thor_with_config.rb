# frozen_string_literal: true

require "thor"
require_relative "keys"
require_relative "compile_options"
require_relative "config"

module Metanorma
  module Cli
    class ThorWithConfig < Thor
      def initialize(args = [], local_options = {}, config = {}) # rubocop:disable Metrics/MethodLength
        if local_options.is_a?(Array)
          @option_tokens = local_options.dup
        else
          @preparsed_options = local_options
        end
        if config.is_a?(Hash)
          @command_option_definitions =
            config[:command_options]
        end
        @initializing = true
        super
      ensure
        @initializing = false
      end

      no_commands do
        # The effective options of this invocation, resolved once from
        # Thor defaults, the config files, METANORMA_* env vars and the
        # explicit CLI options (see Config::Resolver for the precedence).
        def options
          # Thor::Base#initialize merges the parent/subcommand class
          # options into the parsed options through this reader; until
          # that merge has happened, hand back Thor's raw options.
          return super if @initializing
          return @options if @options_resolved

          resolve_options(super.to_hash)
        end

        # The compile-relevant subset of a wider command's options, in
        # the engine spelling.
        def filter_compile_options(options)
          CompileOptions.from(options).to_override_options
        end
      end

      private

      def resolve_options(thor_options)
        @options = Config::Resolver.new(
          defaults: thor_options,
          definitions: option_definitions,
          explicit: explicit_options,
        ).resolve
        @options_resolved = true
        Metanorma::Cli.last_resolved_options = @options
        @options
      end

      def explicit_options
        return Keys.symbolize(@preparsed_options) if @preparsed_options

        Config::Resolver.explicit_options(@option_tokens, option_definitions)
      end

      def option_definitions
        @option_definitions ||=
          self.class.class_options.merge(@command_option_definitions || {})
      end
    end
  end
end
