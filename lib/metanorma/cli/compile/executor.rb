# frozen_string_literal: true

module Metanorma
  module Cli
    module Compile
      # Selects the executor for a run of +document_count+ documents: the
      # Ractor worker pool when the run is a pool run (more than one
      # document and the pool enabled), the in-process sequential executor
      # otherwise. Both executors implement the same contract:
      #
      #   #compile(jobs) -> Array<Result>   (in job order; errors are data)
      module Executor
        module_function

        def for(document_count, workers: WorkerPool.workers,
                precono_output: nil, compiler_class: Compiler)
          if PoolExecutor.applicable?(document_count, workers)
            PoolExecutor.new(workers: workers, precono_output: precono_output)
          else
            SequentialExecutor.new(
              diagnostics: precono_output&.diagnostics? == true,
              compiler_class: compiler_class,
            )
          end
        end
      end
    end
  end
end
