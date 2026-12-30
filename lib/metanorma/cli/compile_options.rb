# frozen_string_literal: true

module Metanorma
  module Cli
    # Immutable model of the options of one compile run.
    #
    # Built from the resolved CLI options, it owns the whole
    # CLI -> Metanorma::Compile translation in one place: the CLI-only
    # switches dropped before the engine sees the options, the CLI spellings
    # that differ from the engine's option names, and the derived values
    # (extract/extract_type, extension_keys, require, base_dir) computed
    # once instead of in every caller.
    class CompileOptions
      # CLI switches the CLI consumes itself; never forwarded to the engine.
      CLI_ONLY = %i[
        file_list version log_messages diagnostics_jsonl log_jsonl log_level
      ].freeze

      # CLI option name => engine option name where the engine spells it
      # differently.
      ENGINE_RENAMES = { no_valid: :novalid }.freeze

      # The compile options shared with the commands that embed a compile
      # (collection, site generate) — the `--`-shared core of `compile`.
      COMPILE_KEYS = %i[
        agree_to_terms install_fonts continue_without_fonts progress strict
        no_valid extensions
      ].freeze

      class << self
        def from(options)
          new(options)
        end

        # The compile-relevant subset of a wider command's options (e.g.
        # `site generate`, `collection`), as a CompileOptions.
        def extract(options)
          from(options.select { |key, _| COMPILE_KEYS.include?(key.to_sym) })
        end
      end

      # The resolved CLI options (symbol keys), CLI-only keys included.
      attr_reader :cli

      def initialize(options)
        @cli = symbolize_keys(options || {})
        @engine = build_engine_options
        freeze
      end

      def [](key)
        @cli[key.to_sym]
      end

      def key?(key)
        @cli.key?(key.to_sym)
      end

      def file_list
        self[:file_list]
      end

      def version?
        !self[:version].nil? && self[:version] != false
      end

      def log_messages?
        !self[:log_messages].nil? && self[:log_messages] != false
      end

      def diagnostics_jsonl
        self[:diagnostics_jsonl]
      end

      def log_jsonl
        self[:log_jsonl]
      end

      def log_level
        self[:log_level]
      end

      def no_valid?
        @engine[:novalid] == true
      end

      # The resolved CLI options as a symbol-keyed hash.
      def to_h
        @cli.dup
      end

      # The engine-facing option hash for Metanorma::Compile: CLI-only keys
      # removed, CLI spellings translated, derived values filled in.
      def to_engine_options
        @engine.dup
      end

      # The engine-spelled compile options actually given by the caller
      # (no derived defaults such as base_dir or extract_type): the subset
      # handed to the collection renderer and the site generator, which
      # merge these into each member's own compile options.
      def to_override_options
        @cli.each_with_object({}) do |(key, value), acc|
          next if CLI_ONLY.include?(key) || value.nil?

          acc[ENGINE_RENAMES.fetch(key, key)] = value
        end
      end

      private

      def symbolize_keys(options)
        options.each_with_object({}) do |(key, value), acc|
          acc[key.to_sym] = value
        end
      end

      def build_engine_options
        engine = @cli.each_with_object({}) do |(key, value), acc|
          next if CLI_ONLY.include?(key) || value.nil?

          acc[key] = value
        end
        apply_renames(engine)
        apply_extract(engine)
        apply_extensions(engine)
        apply_require(engine)
        engine[:base_dir] ||= Dir.pwd
        engine
      end

      def apply_renames(engine)
        ENGINE_RENAMES.each do |cli_key, engine_key|
          next unless engine.key?(cli_key)

          engine[engine_key] = engine.delete(cli_key)
        end
      end

      def apply_extract(engine)
        parts = split_list(engine.delete(:extract))
        engine[:extract_type] = parts.map(&:to_sym)
        engine[:extract] = parts.first unless parts.empty?
      end

      def apply_extensions(engine)
        parts = split_list(engine.delete(:extensions))
        engine[:extension_keys] = parts.map(&:to_sym) unless parts.empty?
      end

      def apply_require(engine)
        return unless engine[:require]

        engine[:require] = Array(engine[:require])
      end

      # `a,b` or an already-split list -> stripped non-empty strings.
      def split_list(value)
        parts = value.is_a?(Array) ? value : value.to_s.split(",")
        parts.map { |part| part.to_s.strip }.reject(&:empty?)
      end
    end
  end
end
