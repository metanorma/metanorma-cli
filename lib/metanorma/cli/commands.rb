# frozen_string_literal: true

module Metanorma
  module Cli
    module Commands
      autoload :Amendments, "metanorma/cli/commands/amendments"
      autoload :Changes, "metanorma/cli/commands/changes"
      autoload :Diff, "metanorma/cli/commands/diff"
      autoload :ExportConfig, "metanorma/cli/commands/export_config"
    end
  end
end
