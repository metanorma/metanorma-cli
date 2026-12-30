# frozen_string_literal: true

require "thor"

module Metanorma
  module Cli
    class ThorWithConfig < Thor
      def initialize(args = [], local_options = {}, config = {})
        if local_options.is_a?(Array)
          @raw_option_tokens = local_options.dup
        else
          @preparsed_options = local_options
        end
        @command_option_definitions = config[:command_options]
        super
        # Thor's initialize calls #options before merging the subcommand's
        # inherited class options (e.g. progress); drop that early memo.
        @resolved_options = nil
      end

      no_commands do
        # The effective options of this invocation, resolved once from Thor
        # defaults, the config files, METANORMA_* env vars and the explicit
        # CLI options (see ConfigResolver for the precedence).
        # rubocop:disable-next Naming/MemoizedInstanceVariableName
        def options
          @resolved_options ||= ConfigResolver.new(
            defaults: super.to_hash,
            definitions: option_definitions,
            explicit: explicit_options,
          ).resolve
        end

        # The compile-relevant subset of a wider command's options, in the
        # engine spelling.
        def filter_compile_options(options)
          CompileOptions.extract(options).to_override_options
        end
      end

      private

      def explicit_options
        return Keys.symbolize(@preparsed_options) if @preparsed_options

        ConfigResolver.explicit_options(@raw_option_tokens,
                                        option_definitions)
      end

      def option_definitions
        @option_definitions ||=
          self.class.class_options.dup.merge(@command_option_definitions || {})
      end
    end
  end
end
