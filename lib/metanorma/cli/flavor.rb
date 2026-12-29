require "metanorma/cli/flavor_seal"

module Metanorma
  module Cli
    class Command < ThorWithConfig
      DEPENDENCY_GEMS =
        %w(html2doc isodoc metanorma-utils mn2pdf mn-requirements isodoc-i18n
           metanorma-core metanorma-plugin-glossarist metanorma-plugin-lutaml
           metanorma-taste relaton-cli pubid glossarist fontist
           plurimath expressir xmi lutaml emf2svg unitsml
           vectory ogc-gml oscal suma canon).freeze

      EXPORT_CONFIG_FLAVOR_FILES = [
        "metanorma/*/*.adoc",
        "isodoc/*/html/*",
        "isodoc/*/*.xsl",
        "isodoc/*/*.yml",
        "isodoc/*/*.yaml",
        "relaton/render/*.yml",
        "relaton/render/*.yaml",
        "relaton/render-isodoc/**/*.yml",
        "metanorma/*/*-style.yml",
      ].freeze

      private

      def print_doctypes_table(type)
        ret = flavor_dictionary
        if type && ret[type.to_sym]
          new = {}
          new[type.to_sym] = ret[type.to_sym]
          ret = new
        end
        table_data = ret.map do |k, v|
          [k, v[:input], join_keys(v[:format_keys])]
        end
        UI.table(["Type", "Input", "Supported output format"], table_data)
      end

      def flavor_dictionary
        Metanorma::Cli.load_flavors
        harness_keys = harness_format_keys
        processors = Metanorma::Registry.instance.processors
        ret = {}
        processors.each do |type_sym, processor|
          ret[type_sym] = flavor_dictionary_flavor(processor, harness_keys)
        end
        flavor_dictionary_bases(ret, processors)
        flavor_dictionary_taste(ret, harness_keys.map(&:to_s))
        ret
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

      def single_type_extensions(type)
        dict, ret = single_type_extensions_prep(type)
        dict or return ret
        single_type_extensions_lookup(dict, type)
      end

      def single_type_extensions_lookup(dict, type)
        k = dict[type.to_sym][:format_keys]
        UI.say("Supported extensions: #{join_keys(k)}.")
        b = dict[type.to_sym][:base_flavor] and UI.say("Base flavor: #{b}")
        n = dict[type.to_sym][:native_keys] and
          UI.say("Flavor extensions: #{join_keys n}")
      end

      def single_type_extensions_prep(type)
        type or return [nil, false]
        ret = flavor_dictionary
        unless ret[type.to_sym]
          UI.say("Couldn't load #{type}, please provide a valid type!")
          return [nil, true]
        end
        [ret, true]
      end

      def all_type_extensions
        message = "Supported extensions per type: \n"
        ret = flavor_dictionary
        ret.each do |k, v|
          v[:base_flavor] and b = " (base flavor: #{v[:base_flavor]})"
          v[:native_keys] and
            n = ". (Flavor extensions: #{join_keys(v[:native_keys])})"
          message += "#{k}#{b}: #{join_keys(v[:format_keys])}#{n}.\n"
        end
        UI.say(message)
      end

      def backend_version(type)
        type and UI.say(find_backend(type).version)
      end

      def backend_processors
        @backend_processors ||= begin
          Metanorma::Cli.load_flavors
          Metanorma::Registry.instance.processors
        end
      end

      def find_backend(type)
        load_flavours(type)
        Metanorma::Registry.instance.find_processor(type&.to_sym)
      end

      def supported_backends
        UI.say("Metanorma #{Metanorma::VERSION}")
        UI.say("Metanorma::Cli #{VERSION}")
        Metanorma::Cli.load_flavors
        Metanorma::Registry.instance.processors.map do |_type, processor|
          UI.say(processor.version)
        end
      end

      def dependencies_versions
        versions = Gem.loaded_specs
        DEPENDENCY_GEMS.sort.each do |k|
          spec = versions[k] || installed_gem_spec(k) or next
          UI.say("#{k} #{spec.version}")
        end
      end

      # gems installed but not loaded by the version command itself
      # (e.g. emf2svg) are still reported, from the installed specs
      def installed_gem_spec(name)
        Gem::Specification.find_by_name(name)
      rescue Gem::LoadError
        nil
      end

      def join_keys(keys)
        [keys[0..-2].join(", "), keys.last].join(" and ")
      end

      def create_new_document(name, options)
        Metanorma::Cli::Generator.run(
          name,
          type: options[:type],
          doctype: options[:doctype],
          template: options[:template],
          overwrite: options[:overwrite],
        )
      end

      def load_flavours(type)
        Metanorma::Cli.load_flavors
        type and Metanorma::Core::FlavorLoader.load_flavor(type)
      end

      def select_wildcard_documents(filename)
        if filename.include?("*")
          Dir.glob(Pathname.new(filename))
        end
      end

      # The documents of this run: the ones a --file-list declares, or the
      # FILENAME argument (itself possibly a quoted glob).
      def compile_corpus(file_name)
        return file_list_documents(file_name) if options[:file_list]

        select_wildcard_documents(file_name) || [file_name]
      end

      # Nothing to compile from: either the caller named options but no
      # document, or wants the usage.
      def compile_without_input
        if options.keys.size >= 2
          UI.say("Need to specify a file to process")
        else
          invoke :help
        end
      end

      # --file-list: compile exactly the documents the list declares. A
      # positional FILENAME next to the list is a mistake rather than a
      # merge - the list is the whole corpus of this run.
      def file_list_documents(file_name)
        if file_name
          raise Errors::InvalidArgumentsError,
                "Specify either --file-list or a FILENAME, not both"
        end
        FileList.read(options[:file_list])
      end

      def compile_document(filename, options, precono = nil)
        check_mko_exporter(options[:extensions])
        Metanorma::Cli.load_flavors
        errors = compile_document_errors(filename, options, precono)
        raise Errors::CompilationError, errors if errors.any?
      end

      def compile_document_errors(filename, options, precono)
        if precono&.diagnostics?
          compiler = Metanorma::Cli::Compiler.new(filename, options)
          begin
            compiler.compile
          ensure
            precono.add_diagnostics(compiler.diagnostics)
          end
        else
          Metanorma::Cli::Compiler.compile(filename, options)
        end
      end

      # Compile several documents, over the Ractor worker pool when
      # WorkerPool.use_pool? says the run is a pool run (more than one
      # document and METANORMA_RACTOR_WORKERS enabled). --diagnostics-jsonl
      # and --log-jsonl collect across the whole run.
      def compile_documents(documents)
        precono = Metanorma::Cli::PreconoOutput.new(options)
        precono.start
        begin
          compile_documents_with_precono(documents, precono)
        ensure
          precono.finish
        end
      end

      def compile_documents_with_precono(documents, precono)
        if WorkerPool.use_pool?(documents.size)
          compile_documents_in_pool(documents, precono)
        else
          documents.each do |document|
            compile_document(document, options.dup, precono)
          end
        end
      end

      def compile_documents_in_pool(documents, precono = nil)
        check_mko_exporter(options[:extensions])
        Metanorma::Cli.load_flavors
        FlavorSeal.seal!(options[:type])
        errors = WorkerPool.new(precono_output: precono)
          .compile(pool_jobs(documents)).flat_map { |result| result[:errors] }
        raise Errors::CompilationError, errors if errors.any?
      end

      def pool_jobs(documents)
        documents.map do |document|
          { file: document, options: pool_compile_options }
        end
      end

      # metanorma's compile option is `novalid`; the CLI spells the switch
      # --no-valid.
      def pool_compile_options
        opts = options.dup
        opts[:novalid] = opts.delete(:no_valid) if opts.key?(:no_valid)
        opts
      end

      def check_mko_exporter(extensions)
        requests_mko = extensions.to_s.split(",").any? do |extension|
          extension.strip.casecmp?("mko")
        end
        return unless requests_mko
        return if mko_available?

        raise Errors::MkoExporterError,
              "MKO output requires the MKO exporter bundled in " \
              "the metanorma gem"
      end

      def export_config_flavor(type)
        base, taste, dir = export_config_flavor_prep(type)
        base or return
        gem_lib_path = export_config_flavor_gem(base) or return
        copied_files = export_config_copy_files(gem_lib_path, dir)
        validate_copied_files_base(copied_files, base, dir)
        taste or return
        export_config_taste(taste, dir)
      end

      def export_config_copy_files(gem_lib_path, dir)
        copied_files = []
        EXPORT_CONFIG_FLAVOR_FILES.each do |pattern|
          full_pattern = gem_lib_path.join(pattern)
          Pathname.glob(full_pattern).each do |source_file|
            copied_files << export_config_copy_file(source_file, gem_lib_path,
                                                    dir)
          end
        end
        copied_files.compact
      end

      def export_config_copy_file(source_file, gem_lib_path, dir)
        source_file.directory? and return
        relative_path = source_file.relative_path_from(gem_lib_path)
        dest_file = Pathname.new(dir).join(relative_path)
        FileUtils.mkdir_p(dest_file.dirname) unless dest_file.dirname.exist?
        FileUtils.cp(source_file, dest_file)
        relative_path.to_s
      end

      def export_config_flavor_prep(type)
        dict = type && flavor_dictionary
        (dict && dict[type.to_sym]) or
          return export_config_flavor_invalid(type)
        FileUtils.mkdir_p("export-config-#{type}")
        base = dict[type.to_sym][:base_flavor]
        [base || type, base ? type : nil, "export-config-#{type}"]
      end

      def export_config_flavor_invalid(type)
        if type
          UI.say("Couldn't load #{type}, please provide a valid type!")
        else
          UI.say("Please specify a standard type")
        end
        [nil, nil, nil]
      end

      def export_config_flavor_gem(base)
        begin
          gem_spec = Gem::Specification.find_by_name("metanorma-#{base}")
        rescue Gem::MissingSpecError
          UI.say("Gem metanorma-#{base} is not installed")
          return
        end
        Pathname.new(gem_spec.full_gem_path).join("lib")
      end

      def validate_copied_files_base(copied_files, base, dir)
        if copied_files.empty?
          UI.say("No matching configuration files found in metanorma-#{base}")
        else
          UI.say("Exported #{copied_files.size} configuration file(s) " \
                 "from metanorma-#{base} to #{dir}")
        end
      end

      def export_config_taste(taste, dir)
        gem_data_path = export_config_taste_gem or return
        source_path = gem_data_path.join(taste.to_s)
        unless source_path.exist?
          UI.say("Taste data directory not found: #{source_path}")
          return
        end
        dest_path = Pathname.new(dir).join("taste")
        copied_files = export_config_taste_copy_files(source_path,
                                                      gem_data_path, dest_path)
        validate_copied_files_taste(copied_files, taste, dest_path)
      end

      def export_config_taste_gem
        begin
          gem_spec = Gem::Specification.find_by_name("metanorma-taste")
        rescue Gem::MissingSpecError
          UI.say("Gem metanorma-taste is not installed")
          return
        end
        Pathname.new(gem_spec.full_gem_path).join("data")
      end

      def export_config_taste_copy_files(source_path, gem_data_path, dest_path)
        pattern = source_path.join("**", "*")
        copied_files = Pathname.glob(pattern).map do |source_file|
          export_config_copy_file(source_file, gem_data_path, dest_path)
        end
        copied_files.compact
      end

      def validate_copied_files_taste(copied_files, taste, dest_path)
        if copied_files.empty?
          UI.say("No files found in metanorma-taste/taste/#{taste}")
        else
          UI.say("Exported #{copied_files.size} taste configuration file(s) " \
                 "from metanorma-taste to #{dest_path}")
        end
      end
    end
  end
end
