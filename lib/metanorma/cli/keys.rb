# frozen_string_literal: true

module Metanorma
  module Cli
    # Explicit key helpers for the CLI's option, environment and config
    # hashes. The CLI used to install metanorma-utils' Hash/Array key
    # patches globally at load time; these methods give the same deep
    # key conversion without mutating core classes.
    module Keys
      module_function

      # Deep-symbolize the keys of a Hash (or Array of hashes).
      def symbolize(value)
        case value
        when Hash
          value.each_with_object({}) do |(key, item), out|
            out[key.to_sym] = symbolize(item)
          end
        when Array then value.map { |item| symbolize(item) }
        else value
        end
      end

      # Deep-stringify the keys of a Hash (or Array of hashes).
      def stringify(value)
        case value
        when Hash
          value.each_with_object({}) do |(key, item), out|
            out[key.to_s] = stringify(item)
          end
        when Array then value.map { |item| stringify(item) }
        else value
        end
      end
    end
  end
end
