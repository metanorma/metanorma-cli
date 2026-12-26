require "thor"
require "metanorma-utils"

module Metanorma
  module Cli
    class ThorWithConfig < Thor
      Hash.include Metanorma::Utils::Hash
      Array.include Metanorma::Utils::Array

      no_commands do
        def options
          original_options = super.to_hash.symbolize_all_keys
          Thor::CoreExt::HashWithIndifferentAccess.new(
            Metanorma::Cli::Commands::Config.load_configs(original_options),
          )
        end

        def filter_compile_options(options)
          copts = %w[
            agree_to_terms
            install_fonts
            continue_without_fonts
            progress
            strict
            no_valid
            extensions
          ]
          selected = options.select { |k, _| copts.include?(k) }.symbolize_all_keys
          if selected.key?(:no_valid)
            selected[:novalid] = selected.delete(:no_valid)
          end
          selected
        end
      end
    end
  end
end
