# frozen_string_literal: true

require "pathname"
require_relative "compile"

module Metanorma
  module Cli
    # Flavor introspection: the flavor dictionary (output formats, base
    # flavors, tastes), extension listings, backend/processor discovery and
    # versions. Driven by the registered processors; it hardcodes no
    # flavor names.
    module FlavorRegistry
      DEPENDENCY_GEMS =
        %w(html2doc isodoc metanorma-utils mn2pdf mn-requirements isodoc-i18n
           metanorma-core metanorma-plugin-glossarist metanorma-plugin-lutaml
           metanorma-taste relaton-cli pubid glossarist fontist
           plurimath expressir xmi lutaml emf2svg unitsml
           vectory ogc-gml oscal suma canon).freeze

      class << self
        # The flavor dictionary: type => { format_keys:, input:,
        # base_flavor:, native_keys: }.
        def dictionary
          Metanorma::Cli.load_flavors
          harness_keys = harness_format_keys
          processors = registered_processors
          ret = {}
          processors.each do |type_sym, processor|
            ret[type_sym] = flavor_dictionary_flavor(processor, harness_keys)
          end
          flavor_dictionary_bases(ret, processors)
          flavor_dictionary_taste(ret, harness_keys.map(&:to_s))
          ret
        end

        # [header, rows] for the list-doctypes table, optionally for one
        # type.
        def doctypes_table(type = nil)
          ret = dictionary
          if type && ret[type.to_sym]
            ret = { type.to_sym => ret[type.to_sym] }
          end
          rows = ret.map do |key, value|
            [key, value[:input], join_keys(value[:format_keys])]
          end
          [["Type", "Input", "Supported output format"], rows]
        end

        # The list-extensions lines for +type+ (all types when nil).
        def extensions_lines(type = nil)
          return single_type_extensions_lines(type) if type

          [all_type_extensions_message]
        end

        # The `metanorma version` lines for +type+ (all flavors and
        # dependency gems when nil). Reads the bundled flavor gem specs
        # without loading the compile stack.
        def version_lines(type = nil)
          type ? version_line_for_type(type) : all_version_lines
        end

        def backend_version(type)
          type and find_backend(type).version
        end

        def all_version_lines
          lines = ["Metanorma #{metanorma_version}",
                   "Metanorma::Cli #{VERSION}"]
          lines.concat(core_processor_lines)
          lines.concat(flavor_version_lines)
          lines + dependencies_versions
        end

        # The processors the consolidated metanorma gem itself registers
        # (Standoc, Generic); read from its version files without loading
        # the compile engine.
        def core_processor_lines
          lines = []
          standoc_line(lines)
          generic_line(lines)
          lines
        end

        def standoc_line(lines)
          require "metanorma/standoc/version"
          require "isodoc/version"
          lines << "Metanorma::Standoc #{Metanorma::Standoc::VERSION}/" \
                   "IsoDoc #{IsoDoc::VERSION}"
        rescue LoadError
          nil
        end

        def generic_line(lines)
          require "metanorma/generic/version"
          lines << "Metanorma::Generic #{Metanorma::Generic::VERSION}"
        rescue LoadError
          nil
        end

        def flavor_version_lines
          flavor_gem_specs.map do |spec|
            "#{Metanorma::Flavor.flavor_label(spec.name)} #{spec.version}"
          end
        end

        def version_line_for_type(type)
          spec = flavor_gem_specs.find { |s| s.name == "metanorma-#{type}" }
          if spec
            return ["#{Metanorma::Flavor.flavor_label(spec.name)} " \
                    "#{spec.version}"]
          end

          # Not a flavor gem entry (taste or unknown type): fall back to
          # the loaded registry, preserving the historical behaviour.
          [backend_version(type)]
        end

        def flavor_gem_specs
          require "metanorma/flavor"
          Metanorma::Flavor.flavor_gem_specs
        end

        def metanorma_version
          require "metanorma/version"
          Metanorma::VERSION
        end

        def processors
          Metanorma::Cli.load_flavors
          registered_processors
        end

        def find_backend(type)
          load_flavours(type)
          Metanorma::Registry.instance.find_processor(type&.to_sym)
        end

        def supported_backends_lines
          lines = ["Metanorma #{Metanorma::VERSION}",
                   "Metanorma::Cli #{VERSION}"]
          processors.each_value do |processor|
            lines << processor.version
          end
          lines
        end

        def dependencies_versions
          versions = Gem.loaded_specs
          DEPENDENCY_GEMS.sort.filter_map do |name|
            spec = versions[name] || installed_gem_spec(name) or next
            "#{name} #{spec.version}"
          end
        end

        def load_flavours(type)
          Metanorma::Cli.load_flavors
          type and Metanorma::Core::FlavorLoader.load_flavor(type)
        end

        def join_keys(keys)
          [keys[0..-2].join(", "), keys.last].join(" and ")
        end

        private

        def registered_processors
          Metanorma::Registry.instance.processors
        end

        def single_type_extensions_lines(type) # rubocop:disable Metrics/MethodLength
          dict = dictionary
          unless dict[type.to_sym]
            return ["Couldn't load #{type}, please provide a valid type!"]
          end

          lookup = dict[type.to_sym]
          lines = ["Supported extensions: #{join_keys(lookup[:format_keys])}."]
          base = lookup[:base_flavor]
          lines << "Base flavor: #{base}" if base
          native = lookup[:native_keys]
          lines << "Flavor extensions: #{join_keys(native)}" if native
          lines
        end

        def all_type_extensions_message # rubocop:disable Metrics/MethodLength
          message = "Supported extensions per type: \n"
          dictionary.each do |key, value|
            base = " (base flavor: #{value[:base_flavor]})" if
              value[:base_flavor]
            native =
              if value[:native_keys]
                ". (Flavor extensions: #{join_keys(value[:native_keys])})"
              end
            message += "#{key}#{base}: #{join_keys(value[:format_keys])}" \
                       "#{native}.\n"
          end
          message
        end

        # gems installed but not loaded by the version command itself
        # (e.g. emf2svg) are still reported, from the installed specs
        def installed_gem_spec(name)
          Gem::Specification.find_by_name(name)
        rescue Gem::LoadError
          nil
        end

        # A flavor entry from its registered processor. A direct flavor
        # carries its own flavor_data (taste-shaped config including
        # output-extensions and base-flavor); a base flavor falls back to
        # the processor's declared output formats.
        def flavor_dictionary_flavor(processor, harness_keys)
          data = processor_flavor_data(processor)
          { format_keys: flavor_dictionary_formats(processor, data,
                                                   harness_keys),
            input: processor.input_format }
        end

        def flavor_dictionary_formats(processor, data, harness_keys)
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

        def flavor_dictionary_bases(ret, processors)
          processors.each do |type_sym, processor|
            data = processor_flavor_data(processor)
            base = base_flavor(type_sym, processor, data) or next
            entry = ret[type_sym]
            entry[:base_flavor] = base
            entry[:native_keys] = ret[base][:format_keys] if ret[base]
          end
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

        # The converter backend a flavor's processor declares. The core
        # renamed the accessor from asciidoctor_backend to converter_backend
        # (metanorma ebd26947c); read either until the CLI requires the
        # renamed core.
        def processor_backend(processor)
          return unless processor.is_a?(Metanorma::Processor)
          if processor.respond_to?(:converter_backend)
            return processor.converter_backend
          end

          processor.asciidoctor_backend
        end

        # Core offers these to every flavor (json, mko) outside the
        # flavor's own output_formats, so the table reads them from the
        # core.
        def harness_format_keys
          options = Metanorma::Compile::CompileOptions
          return [] unless defined?(options::HARNESS_OUTPUT_FORMATS)

          keys = options::HARNESS_OUTPUT_FORMATS.keys
          if keys.include?(:mko) && !Compile::MkoExporter.available?
            keys.delete(:mko)
          end
          keys
        end

        # A registered processor (a direct flavor) owns its own entry; a
        # lingering taste registration must not override it.
        def flavor_dictionary_taste(ret, harness_keys)
          available_tastes.each do |taste|
            next if ret[taste]

            flavor_dictionary_taste_set(ret, taste, harness_keys)
          end
          ret
        end

        def flavor_dictionary_taste_set(ret, taste, harness_keys)
          format_keys, base_flavor = taste_format_keys(taste)
          return unless base_flavor && ret[base_flavor]

          ret[taste] = { format_keys: Array(format_keys) | harness_keys,
                         base_flavor: base_flavor,
                         native_keys: ret[base_flavor][:format_keys],
                         input: ret[base_flavor][:input] }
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
          [flavor_config_extensions(config),
           taste_base_flavor(type, config)]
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
end
