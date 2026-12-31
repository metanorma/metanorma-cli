# frozen_string_literal: true

require "pathname"
require "metanorma/cli/version"
require "metanorma/cli/errors"

module Metanorma
  autoload :Flavor, "metanorma/flavor" unless const_defined?(:Flavor, false)
  autoload :SiteManifest, "metanorma/site_manifest" unless const_defined?(
    :SiteManifest, false
  )

  module Cli
    CONFIG_DIRNAME = ".metanorma"
    CONFIG_FILENAME = "config.yml"

    autoload :Compile, "metanorma/cli/compile"
    autoload :Log, "metanorma/cli/log"
    autoload :CompileOptions, "metanorma/cli/compile_options"
    autoload :Config, "metanorma/cli/config"
    autoload :Keys, "metanorma/cli/keys"
    autoload :FlavorRegistry, "metanorma/cli/flavor_registry"
    autoload :OptionGroups, "metanorma/cli/option_groups"
    autoload :Compiler, "metanorma/cli/compiler"
    autoload :Generator, "metanorma/cli/generator"
    autoload :Collection, "metanorma/cli/collection"
    autoload :GitTemplate, "metanorma/cli/git_template"
    autoload :SiteGenerator, "metanorma/cli/site_generator"
    autoload :SchemaSiteDetector, "metanorma/cli/schema_site_detector"
    autoload :FileList, "metanorma/cli/file_list"
    autoload :WorkerPool, "metanorma/cli/worker_pool"
    autoload :Progress, "metanorma/cli/progress"
    autoload :GcTuning, "metanorma/cli/gc_tuning"
    autoload :PreconoOutput, "metanorma/cli/precono_output"

    class << self
      # The resolved options of the last invocation (nil before any option
      # is resolved). Used by the error reporter to locate --diagnostics-jsonl.
      attr_accessor :last_resolved_options
    end

    def self.load_flavors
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
    def self.start(arguments)
      self.last_resolved_options = nil
      Log.install!
      if find_command(arguments).empty?
        arguments.unshift("compile")
      end

      Metanorma::Cli::Command.start(arguments)
    rescue SignalException # `Interrupt` inherits from this
      UI.say("Process cancelled, exiting.")
    rescue Errors::FileNotFoundError => e
      print_missing_input(e)
    rescue Errors::CollectionManifestError, Errors::EmptyFileListError => e
      print_say_and_exit("Error: #{e}", 1, e)
    rescue Errors::InvalidArgumentsError, Errors::MkoExporterError => e
      print_error_and_exit(e.message, e)
    rescue Errors::CompilationError => e
      print_compilation_errors_and_exit(e)
    rescue Errors::FatalCompilationError => e
      print_fatal_summary(e)
    end

    def self.print_missing_input(error)
      print_say_and_exit("Error: #{error}. \nNot sure what to run? " \
                         "try: metanorma help", Errno::ENOENT::Errno, error)
    end

    def self.print_say_and_exit(message, status, error = nil,
                                diagnostic_message: nil)
      Log.info(message)
      record_cli_diagnostic(error, diagnostic_message) if error
      exit(status)
    end

    def self.print_error_and_exit(message, error = nil)
      Log.error(message)
      record_cli_diagnostic(error) if error
      exit(1)
    end

    def self.print_compilation_errors_and_exit(error)
      errors =
        error.is_a?(Errors::CompilationError) ? error.errors : Array(error)
      errors.each { |item| Log.error(item) }
      record_cli_diagnostic(error, errors.join("\n"))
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
      Log.error(error.message)
      record_cli_diagnostic(error, error.message)
      exit(-1)
    end

    # Record the CLI error as a Precono::Diagnostic (CLI_* code) in the
    # run's --diagnostics-jsonl file, when one was requested.
    def self.record_cli_diagnostic(error, message = nil)
      return unless error

      diagnostic = Log.diagnostic_for(error, message: message)
      PreconoOutput.append_diagnostic(last_resolved_options, diagnostic)
    end
  end
end

require "metanorma/cli/command"
