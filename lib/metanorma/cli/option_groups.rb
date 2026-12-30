# frozen_string_literal: true

module Metanorma
  module Cli
    # Thor option declarations shared by the commands that embed a compile
    # (`compile`, `collection`, `site generate`): declared once and applied
    # to each command class.
    module OptionGroups
      SHARED_COMPILE_FLAGS = {
        agree_to_terms: {
          type: :boolean,
          desc: "Agree / Disagree with all third-party licensing terms " \
                "presented (WARNING: do know what you are agreeing with!)",
        },
        install_fonts: {
          type: :boolean, default: true,
          desc: "Install required fonts"
        },
        continue_without_fonts: {
          type: :boolean,
          desc: "Continue processing even when fonts are missing",
        },
        strict: {
          aliases: "-S", type: :boolean,
          desc: "Strict compilation: abort if there are any errors"
        },
        no_valid: {
          type: :boolean, default: false,
          desc: "Skip document validation"
        },
      }.freeze

      module_function

      # Apply a declared option group to a Thor command class, through
      # Thor's own `option` declaration.
      def apply(klass, group)
        group.each { |name, spec| klass.option(name, **spec) }
      end
    end
  end
end
