# frozen_string_literal: true

require "pathname"
require "fileutils"
require_relative "../flavor_registry"
require_relative "../ui"

module Metanorma
  module Cli
    module Commands
      # The `metanorma export-config TYPE` action: copies a flavor's
      # configuration files (and taste data, for a taste) into
      # export-config-TYPE/.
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

        def initialize(type = nil)
          @type = type
        end

        def run
          base, taste, dir = flavor_prep
          base or return
          gem_lib_path = flavor_gem(base) or return
          copied_files = copy_files(gem_lib_path, dir)
          validate_copied_files_base(copied_files, base, dir)
          taste or return
          export_taste(taste, dir)
        end

        private

        def flavor_prep
          dict = @type && FlavorRegistry.dictionary
          (dict && dict[@type.to_sym]) or return invalid_flavor
          FileUtils.mkdir_p("export-config-#{@type}")
          base = dict[@type.to_sym][:base_flavor]
          [base || @type, base ? @type : nil, "export-config-#{@type}"]
        end

        def invalid_flavor
          if @type
            UI.say("Couldn't load #{@type}, please provide a valid type!")
          else
            UI.say("Please specify a standard type")
          end
          [nil, nil, nil]
        end

        def flavor_gem(base)
          gem_spec = Gem::Specification.find_by_name("metanorma-#{base}")
          Pathname.new(gem_spec.full_gem_path).join("lib")
        rescue Gem::MissingSpecError
          UI.say("Gem metanorma-#{base} is not installed")
          nil
        end

        def copy_files(gem_lib_path, dir)
          copied_files = []
          FLAVOR_FILES.each do |pattern|
            full_pattern = gem_lib_path.join(pattern)
            Pathname.glob(full_pattern).each do |source_file|
              copied_files << copy_file(source_file, gem_lib_path, dir)
            end
          end
          copied_files.compact
        end

        def copy_file(source_file, gem_lib_path, dir)
          source_file.directory? and return
          relative_path = source_file.relative_path_from(gem_lib_path)
          dest_file = Pathname.new(dir).join(relative_path)
          FileUtils.mkdir_p(dest_file.dirname) unless dest_file.dirname.exist?
          FileUtils.cp(source_file, dest_file)
          relative_path.to_s
        end

        def validate_copied_files_base(copied_files, base, dir)
          if copied_files.empty?
            UI.say("No matching configuration files found in " \
                   "metanorma-#{base}")
          else
            UI.say("Exported #{copied_files.size} configuration file(s) " \
                   "from metanorma-#{base} to #{dir}")
          end
        end

        def export_taste(taste, dir)
          gem_data_path = taste_gem or return
          source_path = gem_data_path.join(taste.to_s)
          unless source_path.exist?
            UI.say("Taste data directory not found: #{source_path}")
            return
          end
          dest_path = Pathname.new(dir).join("taste")
          copied_files = taste_copy_files(source_path, gem_data_path,
                                          dest_path)
          validate_copied_files_taste(copied_files, taste, dest_path)
        end

        def taste_gem
          gem_spec = Gem::Specification.find_by_name("metanorma-taste")
          Pathname.new(gem_spec.full_gem_path).join("data")
        rescue Gem::MissingSpecError
          UI.say("Gem metanorma-taste is not installed")
          nil
        end

        def taste_copy_files(source_path, gem_data_path, dest_path)
          pattern = source_path.join("**", "*")
          copied_files = Pathname.glob(pattern).map do |source_file|
            copy_file(source_file, gem_data_path, dest_path)
          end
          copied_files.compact
        end

        def validate_copied_files_taste(copied_files, taste, dest_path)
          if copied_files.empty?
            UI.say("No files found in metanorma-taste/taste/#{taste}")
          else
            UI.say("Exported #{copied_files.size} taste configuration " \
                   "file(s) from metanorma-taste to #{dest_path}")
          end
        end
      end
    end
  end
end
