# frozen_string_literal: true

module Metanorma
  module Cli
    # Option declarations shared by `compile`, `collection` and
    # `site generate`: each group is declared once here and attached to
    # the Thor command class with {.declare}.
    module OptionGroups
      COMPILE_FLAGS = {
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

      EXTENSIONS = {
        extensions: {
          aliases: "-x", type: :string,
          desc: "Type of extension to generate per type"
        },
      }.freeze

      CHANGED_SINCE = {
        changed_since: {
          type: :string,
          desc: "Git ref: rebuild only the documents whose sources " \
                "changed since it, keeping the existing output of the others",
        },
      }.freeze

      GROUPS = {
        compile_flags: COMPILE_FLAGS,
        extensions: EXTENSIONS,
        changed_since: CHANGED_SINCE,
      }.freeze

      # Declare +groups+ on the Thor command class +klass+. Per-option
      # overrides replace declaration keys (e.g. a command's own
      # description for a shared option).
      def self.declare(klass, *groups, overrides: {})
        groups.each do |group|
          GROUPS.fetch(group).each do |name, declaration|
            options = declaration.merge(overrides.fetch(name, {}))
            klass.option(name, **options)
          end
        end
      end
    end
  end
end
