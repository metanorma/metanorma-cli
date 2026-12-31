# frozen_string_literal: true

# Compatibility shim: the former Command/Flavor mixin was split into
# FlavorRegistry (flavor introspection), Commands::ExportConfig and
# OptionGroups (shared option groups); Command itself lives in
# command.rb.
require_relative "command"
require_relative "flavor_registry"
require_relative "option_groups"
require_relative "commands/export_config"
