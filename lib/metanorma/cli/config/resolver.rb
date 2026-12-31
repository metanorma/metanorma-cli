# frozen_string_literal: true

require "thor"
require "yaml"
require_relative "../keys"
require_relative "../errors"

module Metanorma
  module Cli
    module Config
      # Resolves the effective options of one CLI invocation.
      #
      # Precedence, high to low:
      #   1. explicit CLI option
      #   2. METANORMA_<OPTION> environment variable
      #   3. project config (./.metanorma/config.yml, `cli:` section)
      #   4. user config (~/.metanorma/config.yml, `cli:` section)
      #   5. Thor defaults
      #
      # The explicit options come from Thor's own parse of the raw option
      # tokens ({.explicit_options}), so no switch syntax is re-implemented
      # here. Environment variables that are not CLI option overrides
      # (METANORMA_PROGRESS, METANORMA_RACTOR_WORKERS, ...) are ignored.
      class Resolver
        ENV_PREFIX = "METANORMA_"

        # Environment variables that configure the CLI's own machinery
        # rather than a command option of the same name. METANORMA_PROGRESS
        # in particular selects the progress renderer mode (:plain, :json,
        # ...), not the `progress` boolean option.
        RESERVED_ENV = %w[
          METANORMA_PROGRESS
          METANORMA_RACTOR_WORKERS
          METANORMA_NO_GC_TUNING
          METANORMA_GC_TUNED
          METANORMA_ASCII
        ].freeze

        TRUE_VALUES = %w[1 true yes on].freeze
        FALSE_VALUES = %w[0 false no off].freeze

        class << self
          # The explicit options given on the command line, classified
          # with Thor's own Thor::Options parser.
          #
          # @param tokens [Array<String>] the raw option tokens (the
          #   local_options array Thor received)
          # @param definitions [Hash] option name => Thor::Option
          # @return [Hash{Symbol => Object}]
          def explicit_options(tokens, definitions)
            return {} if tokens.nil? || tokens.empty?

            parser = Thor::Options.new(defaultless(definitions), {}, false,
                                       true)
            Keys.symbolize(parser.parse(tokens))
          rescue Thor::Error
            {}
          end

          # Copies of the option definitions without defaults, so the
          # parse result holds only the options the caller actually gave
          # (Thor assigns every option default at parse time).
          def defaultless(definitions)
            definitions.each_with_object({}) do |(key, option), out|
              out[key] = Thor::Option.new(
                option.name,
                type: option.type, aliases: option.aliases.dup,
                required: false, repeatable: option.repeatable
              )
            end
          end

          # The `cli:` section of a config file, symbol keyed ({} when
          # the file or section is absent).
          def config_values(path)
            return {} unless path && File.exist?(path)

            yaml = load_yaml(path)
            return {} unless yaml.is_a?(Hash)

            section = yaml["cli"] || yaml[:cli]
            section.is_a?(Hash) ? Keys.symbolize(section) : {}
          end

          private

          def load_yaml(path)
            ::YAML.load_file(path)
          rescue StandardError
            {}
          end
        end

        attr_reader :defaults, :definitions, :explicit, :env, :config_paths

        def initialize(defaults:, definitions:, explicit: {}, env: ENV,
                       config_paths: nil)
          @defaults = Keys.symbolize(defaults || {})
          @definitions = definitions || {}
          @explicit = Keys.symbolize(explicit || {})
          @env = env
          @config_paths = config_paths || default_config_paths
        end

        # @return [Thor::CoreExt::HashWithIndifferentAccess] the resolved
        #   options of this invocation
        def resolve
          resolved = defaults.dup
          config_paths.each do |path|
            resolved.merge!(self.class.config_values(path))
          end
          resolved.merge!(env_values)
          resolved.merge!(explicit)
          Thor::CoreExt::HashWithIndifferentAccess.new(resolved)
        end

        # The METANORMA_<OPTION> overrides for the declared options.
        def env_values
          option_names.each_with_object({}) do |name, out|
            env_name = "#{ENV_PREFIX}#{name.to_s.upcase}"
            next if RESERVED_ENV.include?(env_name)
            next unless env.key?(env_name)

            out[name] =
              parse_env_value(env_name, env[env_name], option_type(name))
          end
        end

        private

        def default_config_paths
          [Metanorma::Cli.global_config_path,
           Metanorma::Cli.local_config_path]
        end

        def option_names
          @option_names ||= definitions.values.map do |option|
            option.name.to_sym
          end
        end

        def option_type(name)
          definition = definitions.values.find do |option|
            option.name.to_sym == name
          end
          definition&.type
        end

        def parse_env_value(env_name, value, type)
          case type
          when :boolean then parse_boolean(env_name, value)
          when :numeric then parse_numeric(env_name, value)
          else value.to_s
          end
        end

        def parse_boolean(env_name, value)
          text = value.to_s.strip.downcase
          return true if TRUE_VALUES.include?(text)
          return false if FALSE_VALUES.include?(text)

          raise Errors::InvalidArgumentsError,
                "Invalid boolean value for #{env_name}: #{value.inspect} " \
                "(expected true/false, 1/0, yes/no or on/off)"
        end

        def parse_numeric(env_name, value)
          Integer(value.to_s.strip, 10)
        rescue ArgumentError
          raise Errors::InvalidArgumentsError,
                "Invalid numeric value for #{env_name}: #{value.inspect}"
        end
      end
    end
  end
end
