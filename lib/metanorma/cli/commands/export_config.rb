# frozen_string_literal: true

require "fileutils"
require "pathname"

module Metanorma
  module Cli
    module Commands
      # `metanorma export-config TYPE`: copy a flavor's (or taste's)
      # configuration files from the installed flavor gem into
      # export-config-<type>/.
      class ExportConfig
        FLAVOR_FILES = [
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

        def initialize(type, registry: FlavorRegistry.new)
          @type = type
          @registry = registry
        end

        def run
          base, taste, dir = flavor_prep
          base or return
          gem_lib_path = flavor_gem_path(base) or return
          copied = copy_files(FLAVOR_FILES, gem_lib_path, dir)
          report_base(copied, base, dir)
          taste or return

          export_taste(taste, dir)
        end

        private

        attr_reader :type, :registry

        def flavor_prep
          return invalid_type unless type && registry.valid?(type)

          dir = "export-config-#{type}"
          FileUtils.mkdir_p(dir)
          base = registry.entry(type).base_flavor
          [base || type, base ? type : nil, dir]
        end

        def invalid_type
          if type
            UI.say("Couldn't load #{type}, please provide a valid type!")
          else
            UI.say("Please specify a standard type")
          end
          [nil, nil, nil]
        end

        def flavor_gem_path(base)
          spec = Gem::Specification.find_by_name("metanorma-#{base}")
          Pathname.new(spec.full_gem_path).join("lib")
        rescue Gem::MissingSpecError
          UI.say("Gem metanorma-#{base} is not installed")
          nil
        end

        def copy_files(patterns, gem_lib_path, dir)
          patterns.flat_map do |pattern|
            Pathname.glob(gem_lib_path.join(pattern)).filter_map do |source|
              copy_file(source, gem_lib_path, dir)
            end
          end
        end

        def copy_file(source, root, dir)
          return if source.directory?

          relative = source.relative_path_from(root)
          dest = Pathname.new(dir).join(relative)
          FileUtils.mkdir_p(dest.dirname) unless dest.dirname.exist?
          FileUtils.cp(source, dest)
          relative.to_s
        end

        def report_base(copied, base, dir)
          if copied.empty?
            UI.say("No matching configuration files found in " \
                   "metanorma-#{base}")
          else
            UI.say("Exported #{copied.size} configuration file(s) " \
                   "from metanorma-#{base} to #{dir}")
          end
        end

        def export_taste(taste, dir)
          gem_data_path = taste_gem_path or return
          source_path = gem_data_path.join(taste.to_s)
          return missing_taste(source_path) unless source_path.exist?

          dest_path = Pathname.new(dir).join("taste")
          copied = copy_tree(source_path, gem_data_path, dest_path)
          report_taste(copied, taste, dest_path)
        end

        def missing_taste(source_path)
          UI.say("Taste data directory not found: #{source_path}")
          nil
        end

        def copy_tree(source_path, root, dest_path)
          Pathname.glob(source_path.join("**", "*")).filter_map do |source|
            copy_file(source, root, dest_path)
          end
        end

        def taste_gem_path
          spec = Gem::Specification.find_by_name("metanorma-taste")
          Pathname.new(spec.full_gem_path).join("data")
        rescue Gem::MissingSpecError
          UI.say("Gem metanorma-taste is not installed")
          nil
        end

        def report_taste(copied, taste, dest_path)
          if copied.empty?
            UI.say("No files found in metanorma-taste/taste/#{taste}")
          else
            UI.say("Exported #{copied.size} taste configuration " \
                   "file(s) from metanorma-taste to #{dest_path}")
          end
        end
      end
    end
  end
end
