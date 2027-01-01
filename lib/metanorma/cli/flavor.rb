module Metanorma
  module Cli
    class Command < ThorWithConfig
      DEPENDENCY_GEMS =
        %w(html2doc metanorma-utils mn2pdf mn-requirements
           metanorma-core metanorma-plugin-glossarist metanorma-plugin-lutaml
           metanorma-taste relaton-cli pubid glossarist fontist
           plurimath expressir xmi lutaml emf2svg unitsml
           claricle ogc-gml oscal suma canon).freeze

      EXPORT_CONFIG_FLAVOR_FILES = [
        "metanorma/*/*.adoc",
        "metanorma/*/xsl/*.xsl",
        "metanorma/*/i18n/*.yml",
        "metanorma/*/i18n/*.yaml",
        "metanorma/*/presentation/html/*",
        "metanorma/*/presentation/*.yml",
        "metanorma/*/presentation/*.yaml",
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
        ret = {}
        Metanorma::Registry.instance.processors.each do |type_sym, processor|
          formats = processor.output_formats.keys | harness_keys
          ret[type_sym] = { format_keys: formats,
                            input: processor.input_format }
        end
        flavor_dictionary_taste(ret, harness_keys.map(&:to_s))
        ret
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

      def mko_available?
        Kernel.require "metanorma/mko"
        Kernel.require "metanorma/mko/model"
        true
      rescue LoadError, StandardError
        false
      end

      def flavor_dictionary_taste(ret, harness_keys)
        available_tastes.each do |taste|
          format_keys, base_flavor = taste_format_keys(taste)
          next unless ret[base_flavor]

          ret[taste] = { format_keys: Array(format_keys) | harness_keys,
                         base_flavor: base_flavor,
                         native_keys: ret[base_flavor][:format_keys],
                         input: ret[base_flavor][:input] }
        end
        ret
      end

      def available_tastes
        # The core table can be empty until the taste register has booted.
        tastes = Metanorma::Core::Flavors.available_tastes if
          defined?(Metanorma::Core::Flavors)
        return tastes if tastes&.any?

        Metanorma::TasteRegister.instance.available_tastes
      end

      def taste_format_keys(type)
        c = Metanorma::TasteRegister.instance.get_config(type.to_sym)
        k1 = c.base_override.value_attributes.output_extensions&.split(",")
        [k1, c.base_flavor.to_sym]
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
          abort "Specify either --file-list or a FILENAME, not both"
        end
        FileList.read(options[:file_list])
      end

      def compile_document(filename, options)
        check_mko_exporter(options[:extensions])
        # Compile loads the requested document type's flavor through
        # FlavorLoader (Compile#validate_type!), so a single-document
        # compile does not load every installed flavor gem.
        errors = Metanorma::Cli::Compiler.compile(filename, options)
        errors.each { |error| Util.log(error, :error) }
        abort if errors.any?
      end

      # Compile several documents, over the Ractor worker pool when
      # WorkerPool.use_pool? says the run is a pool run (more than one
      # document and METANORMA_RACTOR_WORKERS enabled).
      def compile_documents(documents)
        if WorkerPool.use_pool?(documents.size)
          compile_documents_in_pool(documents)
        else
          documents.each { |document| compile_document(document, options.dup) }
        end
      end

      def compile_documents_in_pool(documents)
        check_mko_exporter(options[:extensions])
        Metanorma::Cli.load_flavors
        Metanorma::Compile::RactorSeal.seal!
        jobs = documents.map do |document|
          { file: document, options: pool_compile_options }
        end
        errors = WorkerPool.new.compile(jobs).flat_map { |result| result[:errors] }
        errors.each { |error| Util.log(error, :error) }
        abort if errors.any?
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

        abort "MKO output requires the metanorma-mko gem"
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
