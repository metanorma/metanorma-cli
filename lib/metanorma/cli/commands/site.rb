# frozen_string_literal: true

require "pathname"
require "metanorma/cli/thor_with_config"

module Metanorma
  module Cli
    module Commands
      class Site < ThorWithConfig
        SITE_OUTPUT_DIRNAME = "_site"

        desc "generate [SITE_MANIFEST_PATH]", "Generate site from collection"
        option :config,
               aliases: "-c",
               desc: "Metanorma configuration file " \
                     "(deprecated: use the first argument of " \
                     "the command instead)"

        option :output_dir,
               aliases: "-o",
               default: Pathname.pwd.join(SITE_OUTPUT_DIRNAME).to_s,
               desc: "Output directory for generated site"

        option :output_filename_template,
               default: nil,
               desc: "Liquid template to generate output filenames " \
                     "(using Relaton model)"

        OptionGroups.apply(self, OptionGroups::SHARED_COMPILE_FLAGS)

        option :stylesheet,
               aliases: "-s",
               desc: "Stylesheet file path " \
                     "(relative to the current working directory) " \
                     "for rendering HTML page"

        option :template_dir,
               aliases: "-t",
               desc: "Liquid template directory " \
                     "(relative to the current working directory) " \
                     "to render site design"

        option :changed_since,
               type: :string,
               desc: "Git ref: rebuild only the loose documents and " \
                     "collection members whose sources changed since " \
                     "it, keeping the existing output of the others"

        option :extensions,
               aliases: "-x",
               desc: "Comma-separated list of output formats to generate " \
                     "(e.g. html,rxl); overrides the manifest `extensions:` " \
                     "key and any per-collection `format:`. " \
                     "Default: all formats the flavor supports"

        # If no argument is provided, work out the base
        # path to use for calculation of full paths for
        # files referenced in the site manifest.
        #
        # Additionally, if the config file is not provided,
        # use the current working directory as the base path.
        # If the config file is provided, use the directory
        # of the config file as the base path.
        #
        # If the source path is a file and no config file is provided,
        # treat the source path as the config file.
        # Similar to the above, use the directory of the config file
        # as the base path.
        #
        # For stylesheet and template_dir options, and if they are
        # relative paths, they will be resolved relative to whatever
        # defined them.
        #
        # So, if they are provided via the command line,
        # resolve them relative to the current working directory.
        # If they are provided via the site manifest,
        # resolve them relative to the site manifest's directory.
        def generate(manifest_path = nil)
          my_options = options.dup # because options is not modifiable
          Cli::Collection.validate_changed_since!(my_options[:changed_since])
          base_path = calculate_base_path!(my_options, manifest_path).realpath
          calculate_full_paths!(my_options)
          generate_site(base_path, my_options)
        rescue Cli::Collection::UnsupportedChangedSinceError => e
          UI.say(e.message)
        rescue Cli::Errors::InvalidManifestFileError
          UI.error("Invalid data in: #{options[:config]}")
        end

        private

        def generate_site(base_path, my_options)
          Cli::SiteGenerator.generate!(
            base_path, my_options, filter_compile_options(my_options)
          )
          UI.say("Site has been generated at #{options[:output_dir]}")
        end

        # Make relative paths absolute.
        def calculate_full_paths!(my_options)
          %i[stylesheet template_dir].each do |key|
            if my_options[key]
              path = Pathname.new(my_options[key])
              if path.relative?
                my_options[key] = Pathname.pwd.join(path)
              end
            end
          end
        end

        # Calculate the base path for the site generation.
        def calculate_base_path!(my_options, manifest_path = nil)
          config_file = options[:config]
          return manifest_base_path(my_options, manifest_path) if manifest_path

          config_file.nil? ? Pathname.pwd : Pathname.new(config_file).dirname
        end

        def manifest_base_path(my_options, manifest_path)
          unless explicit_config_file?(manifest_path)
            return Pathname.new(manifest_path)
          end

          my_options["config"] = manifest_path
          Pathname.new(manifest_path).dirname
        end

        def explicit_config_file?(manifest_path)
          File.file?(manifest_path) && options[:config].nil?
        end
      end
    end
  end
end
