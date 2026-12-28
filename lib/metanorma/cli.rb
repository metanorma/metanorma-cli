# frozen_string_literal: true

require "metanorma"
require "metanorma/flavor"

require "metanorma/site_manifest"

require "metanorma/cli/version"
require "metanorma/cli/errors"
require "metanorma/cli/command"

module Metanorma
  module Cli
    CONFIG_DIRNAME = ".metanorma"
    CONFIG_FILENAME = "config.yml"

    autoload :SchemaSiteDetector, "metanorma/cli/schema_site_detector"
    autoload :FileList, "metanorma/cli/file_list"
    autoload :WorkerPool, "metanorma/cli/worker_pool"
    autoload :Progress, "metanorma/cli/progress"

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
      if document_collection_command?(arguments)
        run_document_collection(arguments)
      end

      if find_command(arguments).empty?
        arguments.unshift("compile")
      end

      Metanorma::Cli::Command.start(arguments)
    rescue SignalException # `Interrupt` inherits from this
      UI.say("Process cancelled, exiting.")
    rescue Errors::FileNotFoundError => e
      UI.say("Error: #{e}. \nNot sure what to run? try: metanorma help")
      exit(Errno::ENOENT::Errno)
    rescue Errors::CollectionManifestError, Errors::EmptyFileListError => e
      UI.say("Error: #{e}")
      exit(1)
    rescue Errors::FatalCompilationError => e
      print_fatal_summary(e)
    end

    COLLECTION_ACTIONS = %w[validate plan build].freeze

    # The config-driven collection site pipeline (validate/plan/build) lives
    # in the metanorma gem's document collection; `metanorma collection
    # FILENAME` without an action keeps the legacy manifest rendering.
    def self.document_collection_command?(arguments)
      arguments.first == "collection" &&
        COLLECTION_ACTIONS.include?(arguments[1])
    end

    def self.run_document_collection(arguments)
      require "metanorma/document"
      status = Metanorma::Document::CLI.run(arguments.dup)
      exit(status.is_a?(Integer) ? status : 0)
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
      $stdout.flush
      $stderr.flush
      UI.error(error.message)
      exit(-1)
    end
  end
end
