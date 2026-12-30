# frozen_string_literal: true

module Metanorma
  module Cli
    # The document compile pipeline: the jobs to compile, the executor that
    # compiles them (in-process or over the Ractor worker pool) and the
    # runner that ties options, diagnostics and errors together.
    module Compile
      autoload :Executor, "metanorma/cli/compile/executor"
      autoload :Job, "metanorma/cli/compile/job"
      autoload :PoolExecutor, "metanorma/cli/compile/pool_executor"
      autoload :Result, "metanorma/cli/compile/result"
      autoload :Runner, "metanorma/cli/compile/runner"
      autoload :SequentialExecutor, "metanorma/cli/compile/sequential_executor"
    end
  end
end
