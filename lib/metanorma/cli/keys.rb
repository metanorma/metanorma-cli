# frozen_string_literal: true

module Metanorma
  module Cli
    # Explicit deep key transformations, replacing the global Hash/Array
    # monkey patches the CLI used to pull in from metanorma-utils.
    module Keys
      module_function

      def symbolize(value)
        case value
        when Hash
          value.each_with_object({}) do |(key, item), acc|
            acc[key.to_sym] = symbolize(item)
          end
        when Array then value.map { |item| symbolize(item) }
        else value
        end
      end

      def stringify(value)
        case value
        when Hash
          value.each_with_object({}) do |(key, item), acc|
            acc[key.to_s] = stringify(item)
          end
        when Array then value.map { |item| stringify(item) }
        else value
        end
      end
    end
  end
end
