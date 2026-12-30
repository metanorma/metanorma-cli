# frozen_string_literal: true

module Metanorma
  module Cli
    # Command behavior for flavors, included into Command: listing and
    # version display (over FlavorRegistry), document creation, and the
    # compile orchestration that runs the compile pipeline (Compile::Runner).
    module FlavorCommands
      private

      def flavor_registry
        @flavor_registry ||= FlavorRegistry.new
      end

      def print_doctypes_table(type)
        entries = flavor_registry.entries
        entries = entries.slice(type.to_sym) if type && entries[type.to_sym]
        table_data = entries.map do |key, entry|
          [key, entry.input, join_keys(entry.format_keys)]
        end
        UI.table(["Type", "Input", "Supported output format"], table_data)
      end

      def single_type_extensions?(type)
        type or return false
        entry = flavor_registry.entry(type)
        unless entry
          UI.say("Couldn't load #{type}, please provide a valid type!")
          return true
        end
        found_extensions(entry)
        true
      end

      def found_extensions(entry)
        UI.say("Supported extensions: #{join_keys(entry.format_keys)}.")
        UI.say("Base flavor: #{entry.base_flavor}") if entry.base_flavor
        UI.say("Flavor extensions: #{join_keys(entry.native_keys)}") if
          entry.native_keys
      end

      def all_type_extensions
        message = +"Supported extensions per type: \n"
        flavor_registry.entries.each do |key, entry|
          base = entry.base_flavor && " (base flavor: #{entry.base_flavor})"
          native = entry.native_keys &&
            ". (Flavor extensions: #{join_keys(entry.native_keys)})"
          message << "#{key}#{base}: #{join_keys(entry.format_keys)}" \
                     "#{native}.\n"
        end
        UI.say(message)
      end

      def backend_version(type)
        type and UI.say(flavor_registry.processor(type).version)
      end

      def supported_backends
        UI.say("Metanorma #{Metanorma::VERSION}")
        UI.say("Metanorma::Cli #{VERSION}")
        flavor_registry.processor_versions.each { |version| UI.say(version) }
      end

      def dependencies_versions
        flavor_registry.dependency_versions.each do |name, version|
          UI.say("#{name} #{version}")
        end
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

      def select_wildcard_documents(filename)
        return unless filename.include?("*")

        Dir.glob(Pathname.new(filename))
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

      # Compile the documents through the compile pipeline: Precono output
      # channels and diagnostics wrap a Compile::Runner run; the Runner
      # selects the sequential or the Ractor-pool executor.
      def compile_documents(documents)
        compile_options = CompileOptions.from(options)
        check_mko_exporter(compile_options[:extensions])
        Metanorma::Cli.load_flavors
        seal_if_pool(compile_options, documents)
        with_precono_output(compile_options) do |precono|
          Compile::Runner.new(precono_output: precono)
            .compile_documents(documents, compile_options)
        end
      end

      def seal_if_pool(compile_options, documents)
        return unless Compile::PoolExecutor.applicable?(documents.size)

        FlavorSeal.seal!(compile_options[:type])
      end

      def with_precono_output(compile_options)
        precono = PreconoOutput.new(compile_options.to_h)
        precono.start
        yield precono
      ensure
        precono&.finish
      end

      def check_mko_exporter(extensions)
        requests_mko = extensions.to_s.split(",").any? do |extension|
          extension.strip.casecmp?("mko")
        end
        return unless requests_mko
        return if flavor_registry.mko_available?

        raise Errors::MkoExporterError,
              "MKO output requires the MKO exporter bundled in " \
              "the metanorma gem"
      end
    end
  end
end
