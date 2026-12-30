# frozen_string_literal: true

require "date"
require "yaml"
require "thor"

module Metanorma
  module Cli
    # Resolves one CLI command's effective options from every source, in
    # descending precedence:
    #
    #   explicit CLI option
    #   > METANORMA_<OPTION> environment variable
    #   > project .metanorma/config.yml
    #   > user ~/.metanorma/config.yml
    #   > Thor option defaults
    #
    # The resolver is built once per command invocation (ThorWithConfig
    # caches the resolved snapshot) instead of re-reading the config files
    # on every `options` access.
    class ConfigResolver
      # Env vars the CLI reads itself as non-option configuration: they are
      # never mapped to an option of the same name.
      RESERVED_ENV_VARS = %w[
        METANORMA_PROGRESS METANORMA_RACTOR_WORKERS
      ].freeze

      TRUTHY = %w[1 true t yes y on].freeze
      FALSY = %w[0 false f no n off].freeze

      class << self
        # The keys given explicitly on the command line, parsed from Thor's
        # raw option tokens with Thor's own option parser (no hand-rolled
        # switch parsing). Returns a symbol-keyed hash.
        def explicit_options(tokens, definitions)
          return {} unless parseable?(tokens, definitions)

          parsed = parse_explicit(tokens, definitions)
          Keys.symbolize(parsed)
        rescue Thor::Error
          {}
        end

        private

        def parseable?(tokens, definitions)
          !tokens.nil? && !tokens.empty? &&
            !definitions.nil? && !definitions.empty?
        end

        # Thor fills every boolean option's default (false) into the parse
        # result; seed each definition with a sentinel so only options
        # actually given on the command line come back.
        def parse_explicit(tokens, definitions)
          sentinel = Object.new
          defaults = definitions.each_key.to_h { |key| [key.to_s, sentinel] }
          parsed = Thor::Options.new(definitions, defaults, false, true)
            .parse(tokens.dup)
          parsed.reject { |_key, value| value.equal?(sentinel) }.to_hash
        end
      end

      def initialize(defaults:, definitions: {}, explicit: {}, env: ENV,
                     config_paths: nil)
        @defaults = Keys.symbolize(defaults || {})
        @definitions = definitions || {}
        @explicit = Keys.symbolize(explicit || {})
        @env = env
        @config_paths = config_paths || default_config_paths
      end

      def resolve
        merged = @defaults
          .merge(config_values)
          .merge(env_values)
          .merge(@explicit)
        Thor::CoreExt::HashWithIndifferentAccess.new(merged)
      end

      private

      def default_config_paths
        [
          Metanorma::Cli.config_path(global: true),
          Metanorma::Cli.config_path,
        ]
      end

      # The `cli:` section of each existing config file, later files
      # overriding earlier ones (the project config overrides the user one).
      def config_values
        @config_paths.each_with_object({}) do |path, acc|
          next unless File.exist?(path)

          cli = config_cli_section(path)
          acc.merge!(Keys.symbolize(cli)) if cli.is_a?(Hash)
        end
      end

      def config_cli_section(path)
        data = ::YAML.safe_load(File.read(path, encoding: "utf-8"),
                                permitted_classes: [Date, Symbol],
                                aliases: true)
        return {} unless data.is_a?(Hash)

        data["cli"] || data[:cli] || {}
      end

      def env_values
        @definitions.each_with_object({}) do |(name, option), acc|
          key = name.to_sym
          env_name = env_var_name(key)
          next if RESERVED_ENV_VARS.include?(env_name)
          next unless @env.key?(env_name)
          next if @env[env_name].nil?

          acc[key] = cast_env(@env[env_name], option, env_name)
        end
      end

      def env_var_name(key)
        "METANORMA_#{key.to_s.upcase}"
      end

      def cast_env(value, option, env_name)
        case option.type
        when :boolean then parse_boolean(value, env_name)
        when :numeric then parse_numeric(value, env_name)
        when :array then parse_array(value)
        else value
        end
      end

      def parse_array(value)
        value.split(",").map(&:strip).reject(&:empty?)
      end

      def parse_boolean(value, env_name)
        normalized = value.to_s.strip.downcase
        return true if TRUTHY.include?(normalized)
        return false if FALSY.include?(normalized)

        raise Errors::InvalidArgumentsError,
              "Invalid boolean value #{value.inspect} for #{env_name}: " \
              "expected one of #{TRUTHY.join(', ')} / #{FALSY.join(', ')}"
      end

      def parse_numeric(value, env_name)
        Integer(value.to_s, 10)
      rescue ArgumentError
        raise Errors::InvalidArgumentsError,
              "Invalid numeric value #{value.inspect} for #{env_name}"
      end
    end
  end
end
