# frozen_string_literal: true

require_relative "../compiler"
require_relative "../worker_pool"
require_relative "sequential_executor"
require_relative "pool_executor"

module Metanorma
  module Cli
    module Compile
      # Executor selection: the one policy method deciding whether a run
      # goes to the in-process sequential executor or to the Ractor worker
      # pool.
      module Executor
        module_function

        # @param jobs [Array<Job>] the documents of the run
        # @param workers [Integer] the configured worker count
        # @return [SequentialExecutor, PoolExecutor]
        def for(jobs, workers: WorkerPool.workers, precono_output: nil,
                compiler: Compiler)
          if pool?(jobs.size, workers)
            PoolExecutor.new(workers: workers,
                             precono_output: precono_output)
          else
            SequentialExecutor.new(compiler: compiler)
          end
        end

        # A run goes to the pool when the pool is usable, more than one
        # worker is configured and there is more than one document.
        def pool?(job_count, workers)
          job_count > 1 && workers.to_i.positive? && WorkerPool.pool_capable?
        end
      end
    end
  end
end
