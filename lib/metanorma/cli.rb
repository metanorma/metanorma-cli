# frozen_string_literal: true

require "pathname"

require "metanorma/cli/version"
require "metanorma/cli/errors"

module Metanorma
  module Cli
    CONFIG_DIRNAME = ".metanorma"
    CONFIG_FILENAME = "config.yml"

    autoload :Collection, "metanorma/cli/collection"
    autoload :Compile, "metanorma/cli/compile"
    autoload :CompileOptions, "metanorma/cli/compile_options"
    autoload :Compiler, "metanorma/cli/compiler"
    autoload :ConfigResolver, "metanorma/cli/config_resolver"
    autoload :Converter, "metanorma/cli/converter"
    autoload :FlavorCommands, "metanorma/cli/flavor"
    autoload :FlavorRegistry, "metanorma/cli/flavor_registry"
    autoload :FlavorSeal, "metanorma/cli/flavor_seal"
    autoload :Generator, "metanorma/cli/generator"
    autoload :GitTemplate, "metanorma/cli/git_template"
    autoload :Keys, "metanorma/cli/keys"
    autoload :Log, "metanorma/cli/log"
    autoload :MetanormaConverter, "metanorma/cli/metanorma_converter"
    autoload :OptionGroups, "metanorma/cli/option_groups"
    autoload :RfcConverter, "metanorma/cli/rfc_converter"
    autoload :SchemaSiteDetector, "metanorma/cli/schema_site_detector"
    autoload :SiteGenerator, "metanorma/cli/site_generator"
    autoload :StsConverter, "metanorma/cli/sts_converter"
    autoload :FileList, "metanorma/cli/file_list"
    autoload :WorkerPool, "metanorma/cli/worker_pool"
    autoload :Progress, "metanorma/cli/progress"
    autoload :GcTuning, "metanorma/cli/gc_tuning"
    autoload :PreconoOutput, "metanorma/cli/precono_output"
    autoload :UI, "metanorma/cli/ui"

    # Load the metanorma engine and its flavor loader on first use: the
    # engine is heavy, and CLI-only commands (help, config, ...) must not
    # pay its load.
    def self.load_engine!
      require "metanorma" unless defined?(Metanorma::Compile)
      require "metanorma/flavor" unless defined?(Metanorma::Flavor)
    end

    def self.load_flavors
      load_engine!
      Metanorma::Flavor.load_flavors
    end

    # Invoking commands
    #
    # In the Metanorma CLI, we've included some custom behavior,
    # like exposing the compiation directly from the root command.
    #
    # So, for this use case we first check if the user is actually
    # trying to compile a document or not, and based on that we'll
    # compile the document or show the help documentation.
    #
    # rubocop:disable-next Metrics/MethodLength
    def self.start(arguments)
      if find_command(arguments).empty?
        arguments.unshift("compile")
      end

      Metanorma::Cli::Command.start(arguments)
    rescue SignalException # `Interrupt` inherits from this
      UI.say("Process cancelled, exiting.")
    rescue Errors::FileNotFoundError => e
      print_missing_input(e)
    rescue Errors::CollectionManifestError, Errors::EmptyFileListError => e
      print_say_and_exit("Error: #{e}", 1)
    rescue Errors::InvalidArgumentsError, Errors::MkoExporterError => e
      print_error_and_exit(e.message)
    rescue Errors::CompilationError => e
      print_compilation_errors_and_exit(e.errors)
    rescue Errors::FatalCompilationError => e
      print_fatal_summary(e)
    end

    def self.print_missing_input(error)
      print_say_and_exit("Error: #{error}. \nNot sure what to run? " \
                         "try: metanorma help", Errno::ENOENT::Errno)
    end

    def self.print_say_and_exit(message, status)
      UI.say(message)
      exit(status)
    end

    def self.print_error_and_exit(message)
      UI.error(message)
      exit(1)
    end

    def self.print_compilation_errors_and_exit(errors)
      errors.each { |error| UI.error(error) }
      exit(1)
    end

    def self.root
      File.dirname(__dir__)
    end

    def self.base_templates_path
      root_path.join("templates", "base")
    end

    def self.templates_path
      home_directory.join("templates")
    end

    def self.home_directory
      Pathname.new(Dir.home).join(CONFIG_DIRNAME)
    end

    def self.global_config_path
      home_directory.join(CONFIG_FILENAME)
    end

    def self.local_config_path
      Pathname.new(Dir.pwd).join(CONFIG_DIRNAME, CONFIG_FILENAME)
    end

    def self.config_path(global: false)
      return global_config_path if global

      local_config_path
    end

    def self.writable_templates_path?
      parent_directory = templates_path.join("..", "..")

      unless parent_directory&.writable?
        raise Errno::EACCES, "No permission to write in this directory"
      end

      true
    end

    def self.root_path
      Pathname.new(Cli.root).join("..")
    end

    def self.with_indifferent_access(options)
      Thor::CoreExt::HashWithIndifferentAccess.new(options)
    end

    def self.find_command(arguments)
      commands = Metanorma::Cli::Command.all_commands.keys
      commands.select { |cmd| arguments.include?(cmd.tr("_", "-")) == true }
    end

    def self.print_fatal_summary(error)
      UI.error(error.message)
      exit(-1)
    end
  end
end

require "metanorma/cli/command"
