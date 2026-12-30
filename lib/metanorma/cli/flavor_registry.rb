# frozen_string_literal: true

module Metanorma
  module Cli
    # The flavors available to this CLI: the registered processors (direct
    # flavors and base flavors) plus any lingering taste registrations,
    # with their input format, output extension keys, base flavor and own
    # extension keys. Everything is discovered from Metanorma::Registry —
    # no hardcoded flavor names.
    class FlavorRegistry
      DEPENDENCY_GEMS =
        %w[html2doc isodoc metanorma-utils mn2pdf mn-requirements isodoc-i18n
           metanorma-core metanorma-plugin-glossarist metanorma-plugin-lutaml
           metanorma-taste relaton-cli pubid glossarist fontist
           plurimath expressir xmi lutaml emf2svg unitsml
           vectory ogc-gml oscal suma canon].freeze

      # One flavor's discovered shape.
      Entry = Data.define(:type, :format_keys, :input, :base_flavor,
                          :native_keys)

      def initialize
        @entries = nil
      end

      # @return [Hash{Symbol => Entry}]
      def entries
        @entries ||= build_entries
      end

      def entry(type)
        type && entries[type.to_sym]
      end

      def valid?(type)
        !entry(type).nil?
      end

      # The registered flavor processors (after loading the flavor gems).
      def processors
        Metanorma::Cli.load_flavors
        Metanorma::Registry.instance.processors
      end

      def processor(type)
        load_flavour(type)
        Metanorma::Registry.instance.find_processor(type&.to_sym)
      end

      def processor_versions
        processors.map { |_type, processor| processor.version }
      end

      # [[gem name, version], ...] for the installed stack dependency gems.
      def dependency_versions
        loaded = Gem.loaded_specs
        DEPENDENCY_GEMS.sort.filter_map do |name|
          spec = loaded[name] || installed_gem_spec(name) or next
          [name, spec.version]
        end
      end

      # MKO (metanorma/mko) ships inside the consolidated metanorma gem:
      # the exporter is the Metanorma::Mko module (metanorma/mko and
      # metanorma/mko/model), not a separate metanorma-mko gem.
      def mko_available?
        Kernel.require "metanorma/mko"
        Kernel.require "metanorma/mko/model"
        defined?(Metanorma::Mko) && Metanorma::Mko.respond_to?(:export)
      rescue LoadError, StandardError
        false
      end

      private

      def load_flavour(type)
        Metanorma::Cli.load_flavors
        type and Metanorma::Core::FlavorLoader.load_flavor(type)
      end

      # gems installed but not loaded by the version command itself
      # (e.g. emf2svg) are still reported, from the installed specs
      def installed_gem_spec(name)
        Gem::Specification.find_by_name(name)
      rescue Gem::LoadError
        nil
      end

      def build_entries
        Metanorma::Cli.load_flavors
        harness_keys = harness_format_keys
        processors = Metanorma::Registry.instance.processors
        entries = {}
        processors.each do |type_sym, processor|
          entries[type_sym] = build_entry(type_sym, processor, harness_keys)
        end
        apply_bases(entries, processors)
        add_tastes(entries, harness_keys.map(&:to_s))
        entries
      end

      # A flavor entry from its registered processor. A direct flavor
      # carries its own flavor_data (taste-shaped config including
      # output-extensions and base-flavor); a base flavor falls back to
      # the processor's declared output formats.
      def build_entry(type_sym, processor, harness_keys)
        data = processor_flavor_data(processor)
        Entry.new(type: type_sym, input: processor.input_format,
                  format_keys: formats_for(processor, data, harness_keys),
                  base_flavor: nil, native_keys: nil)
      end

      def formats_for(processor, data, harness_keys)
        extensions = flavor_data_extensions(data)
        return extensions | harness_keys.map(&:to_s) if extensions

        processor_output_formats(processor) | harness_keys
      end

      def processor_output_formats(processor)
        processor.output_formats.keys |
          processor_document_transformer_formats(processor)
      end

      def processor_document_transformer_formats(processor)
        return [] unless processor.is_a?(Metanorma::Processor)
        return [] unless Metanorma::Processor.public_method_defined?(
          :document_transformers,
        )

        processor.document_transformers
          .select { |_format, spec| spec[:suffix] }.keys
      end

      def processor_flavor_data(processor)
        return unless processor.is_a?(Metanorma::Processor)
        return unless Metanorma::Processor.public_method_defined?(:flavor_data)

        processor.flavor_data
      end

      def flavor_data_config(data)
        data&.config
      end

      def flavor_config_extensions(config)
        override = config&.base_override
        return unless override

        extensions_from_attributes(override.value_attributes)
      end

      def extensions_from_attributes(attributes)
        return unless attributes

        extensions_from_string(attributes.output_extensions)
      end

      def extensions_from_string(raw)
        return if raw.nil? || raw.to_s.strip.empty?

        raw.split(",").map(&:strip).reject(&:empty?)
      end

      def flavor_data_extensions(data)
        flavor_config_extensions(flavor_data_config(data))
      end

      def apply_bases(entries, processors)
        processors.each do |type_sym, processor|
          data = processor_flavor_data(processor)
          base = base_flavor(type_sym, processor, data) or next
          entry = entries[type_sym]
          entries[type_sym] = with_base(entry, base, entries[base])
        end
      end

      def with_base(entry, base, base_entry)
        Entry.new(
          type: entry.type, format_keys: entry.format_keys,
          input: entry.input, base_flavor: base,
          native_keys: base_entry&.format_keys
        )
      end

      # A direct flavor's base flavor: its flavor_data declares one
      # (config.yaml base-flavor), or its processor converts through
      # another flavor's Asciidoctor backend (OIML over ISO).
      def base_flavor(type_sym, processor, data)
        declared = flavor_data_config(data)&.base_flavor
        return declared.to_sym unless declared.nil? || declared.to_s.empty?

        backend = processor_backend(processor)
        backend if backend && backend.to_sym != type_sym.to_sym
      end

      def processor_backend(processor)
        return unless processor.is_a?(Metanorma::Processor)

        processor.asciidoctor_backend
      end

      # Core offers these to every flavor (json, mko) outside the flavor's
      # own output_formats, so the table reads them from the core.
      def harness_format_keys
        options = Metanorma::Compile::CompileOptions
        return [] unless defined?(options::HARNESS_OUTPUT_FORMATS)

        keys = options::HARNESS_OUTPUT_FORMATS.keys
        keys.delete(:mko) if keys.include?(:mko) && !mko_available?
        keys
      end

      # A registered processor (a direct flavor) owns its own entry; a
      # lingering taste registration must not override it.
      def add_tastes(entries, harness_keys)
        available_tastes.each do |taste|
          next if entries[taste]

          add_taste_entry(entries, taste, harness_keys)
        end
        entries
      end

      def add_taste_entry(entries, taste, harness_keys)
        format_keys, base = taste_format_keys(taste)
        return unless base && entries[base]

        base_entry = entries[base]
        entries[taste] = Entry.new(
          type: taste,
          format_keys: Array(format_keys) | harness_keys,
          input: base_entry.input, base_flavor: base,
          native_keys: base_entry.format_keys
        )
      end

      def available_tastes
        # The core table can be empty until the taste register has booted.
        tastes = Metanorma::Core::Flavors.available_tastes if
          defined?(Metanorma::Core::Flavors)
        return tastes if tastes&.any?
        return [] unless defined?(Metanorma::TasteRegister)

        Metanorma::TasteRegister.instance.available_tastes
      end

      def taste_format_keys(type)
        config = taste_config(type)
        [flavor_config_extensions(config), taste_base_flavor(type, config)]
      end

      def taste_config(type)
        return unless defined?(Metanorma::TasteRegister)

        Metanorma::TasteRegister.instance.get_config(type.to_sym)
      end

      def taste_base_flavor(type, config)
        base = config&.base_flavor
        return base.to_sym unless base.nil? || base.to_s.empty?
        return unless defined?(Metanorma::Core::Flavors)

        Metanorma::Core::Flavors.find(type.to_sym)&.base_flavor
      end
    end
  end
end
