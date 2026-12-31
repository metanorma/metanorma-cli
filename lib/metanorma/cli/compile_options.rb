# frozen_string_literal: true

require_relative "keys"
require_relative "errors"

module Metanorma
  module Cli
    # Immutable value model of the CLI compile options, built from the
    # resolved options of one command invocation.
    #
    # It is the single owner of:
    # * the CLI-only keys dropped before a compile (they drive the CLI's
    #   own behaviour, never the compile engine);
    # * the CLI switch -> engine option name table (`no_valid` ->
    #   `novalid`);
    # * `extract` / `extensions` / `require` normalization and the
    #   `base_dir` default;
    # * the typed readers the compile pipeline consumes
    #   ({#no_valid?}, {#diagnostics_jsonl}, {#log_jsonl}, {#log_level}).
    class CompileOptions
      # Options that drive the CLI itself and never reach the compile
      # engine.
      CLI_ONLY_KEYS = %i[file_list version log_messages diagnostics_jsonl
                         log_jsonl log_level].freeze

      # CLI option name -> metanorma compile option name.
      ENGINE_ALIASES = { no_valid: :novalid }.freeze

      # Keys forwarded to the `collection` and `site generate` compile
      # lanes (a compile run described by a wider command's options).
      OVERRIDE_KEYS = %i[
        agree_to_terms install_fonts continue_without_fonts progress
        strict no_valid novalid extensions
      ].freeze

      LOG_LEVELS = %w[trace debug info warn error fatal].freeze
      DEFAULT_LOG_LEVEL = "info"

      # @param options [CompileOptions, Hash] resolved CLI options
      def self.from(options)
        options.is_a?(self) ? options : new(options)
      end

      def initialize(options = {})
        source = options.is_a?(CompileOptions) ? options.to_h : options
        @options = Keys.symbolize(source)
        @log_level = normalize_log_level(@options[:log_level])
        @options.freeze
        freeze
      end

      # The normalized options (symbol keys, frozen).
      def to_h
        @options
      end

      def [](key)
        @options[key.to_sym]
      end

      def fetch(key, *default, &)
        @options.fetch(key.to_sym, *default, &)
      end

      def key?(key)
        @options.key?(key.to_sym)
      end

      def empty?
        @options.empty?
      end

      def keys
        @options.keys
      end

      # A new CompileOptions with +overrides+ merged over these options.
      def merge(overrides = {})
        self.class.new(@options.merge(Keys.symbolize(overrides)))
      end

      # A new CompileOptions without +keys+.
      def except(*keys)
        self.class.new(@options.except(*keys.map(&:to_sym)))
      end

      # --no-valid / no_valid / novalid: skip document validation.
      def no_valid?
        @options[:no_valid] == true || @options[:novalid] == true
      end

      # --diagnostics-jsonl FILE (nil when not requested).
      def diagnostics_jsonl
        path_value(@options[:diagnostics_jsonl])
      end

      # --log-jsonl FILE (nil when not requested).
      def log_jsonl
        path_value(@options[:log_jsonl])
      end

      # The minimum Precono log level (normalized, default "info").
      attr_reader :log_level

      def diagnostics?
        !diagnostics_jsonl.nil?
      end

      def log?
        !log_jsonl.nil?
      end

      # The normalized `extract` list ([] when absent).
      def extract
        list_value(@options[:extract])
      end

      # The normalized `extensions` list ([] when absent).
      def extensions
        list_value(@options[:extensions])
      end

      # The compile engine options: symbol keys, CLI-only keys dropped,
      # engine names, normalized extract/extensions/require and the
      # base_dir default; nil values omitted.
      #
      # @param overrides [Hash] extra options merged before normalizing
      # @return [Hash{Symbol => Object}]
      def to_engine_options(overrides = {})
        opts = @options.merge(Keys.symbolize(overrides))
        CLI_ONLY_KEYS.each { |key| opts.delete(key) }
        translate_aliases!(opts)
        normalize_extract!(opts)
        normalize_extensions!(opts)
        normalize_require!(opts)
        opts[:base_dir] = Dir.pwd if opts[:base_dir].nil?
        opts.compact
      end

      # The compile subset forwarded to the `collection` and `site
      # generate` lanes, in engine spelling (symbol keys, no_valid ->
      # novalid).
      def to_override_options
        selected = @options.slice(*OVERRIDE_KEYS)
        translate_aliases!(selected)
        selected
      end

      private

      def translate_aliases!(opts)
        ENGINE_ALIASES.each do |cli, engine|
          opts[engine] = opts.delete(cli) if opts.key?(cli)
        end
      end

      # `extract: "a,b"` -> `extract: "a"`, `extract_type: %i[a b]`.
      # Without `extract` the engine still receives `extract_type: []`
      # (or the existing normalized `extract_type`). Already normalized
      # input (extract + extract_type) keeps its full extract_type.
      def normalize_extract!(opts)
        values = opts.key?(:extract) ? list_value(opts.delete(:extract)) : []
        existing = opts[:extract_type]
        if values.empty?
          opts[:extract_type] = existing.is_a?(Array) ? existing : []
        else
          opts[:extract] = values.first
          opts[:extract_type] = merge_extract_types(existing, values)
        end
      end

      def merge_extract_types(existing, values)
        types = values.map(&:to_sym)
        return types unless existing.is_a?(Array) && !existing.empty?

        existing.map(&:to_sym) | types
      end

      # `extensions: "html,rxl"` -> `extension_keys: %i[html rxl]`.
      def normalize_extensions!(opts)
        return unless opts.key?(:extensions)

        values = list_value(opts.delete(:extensions))
        return if values.empty?

        existing = Array(opts[:extension_keys]).map(&:to_sym)
        opts[:extension_keys] = existing | values.map(&:to_sym)
      end

      # `require: "lib"` -> `require: ["lib"]`.
      def normalize_require!(opts)
        value = opts[:require]
        return if value.nil? || value.is_a?(Array)

        opts[:require] = [value]
      end

      def list_value(value)
        return [] if value.nil?

        items = value.is_a?(Array) ? value : value.to_s.split(",")
        items.map { |item| item.to_s.strip }.reject(&:empty?)
      end

      def path_value(value)
        text = value.to_s.strip
        text.empty? ? nil : text
      end

      def normalize_log_level(value)
        text = value.to_s.strip.downcase
        return DEFAULT_LOG_LEVEL if text.empty?

        text = "warn" if text == "warning"
        unless LOG_LEVELS.include?(text)
          raise Errors::InvalidArgumentsError,
                "Unknown --log-level #{text.inspect}: expected one " \
                "of #{LOG_LEVELS.join(', ')}"
        end
        text
      end
    end
  end
end
