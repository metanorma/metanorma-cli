# frozen_string_literal: true

module Metanorma
  module Cli
    # The single compile pipeline: value models, executors and the runner
    # that ties options to results (metanorma-cli#599).
    module Compile
      autoload :Job, "metanorma/cli/compile/job"
      autoload :Result, "metanorma/cli/compile/result"
      autoload :Executor, "metanorma/cli/compile/executor"
      autoload :SequentialExecutor, "metanorma/cli/compile/sequential_executor"
      autoload :PoolExecutor, "metanorma/cli/compile/pool_executor"
      autoload :Runner, "metanorma/cli/compile/runner"
      autoload :MkoExporter, "metanorma/cli/compile/mko_exporter"
    end
  end
end
