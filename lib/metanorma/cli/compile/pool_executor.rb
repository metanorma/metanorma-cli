# frozen_string_literal: true

module Metanorma
  module Cli
    module Compile
      # Compiles the jobs over the Ractor worker pool (WorkerPool): each
      # document in its own Ractor with its own Metanorma::Context.
      class PoolExecutor
        def self.applicable?(document_count, workers = WorkerPool.workers)
          WorkerPool.use_pool?(document_count, workers: workers)
        end

        def initialize(workers: WorkerPool.workers, precono_output: nil)
          @workers = workers
          @precono_output = precono_output
        end

        # @return [Array<Result>] in job order
        def compile(jobs)
          return [] if jobs.empty?

          WorkerPool.new(workers: @workers, precono_output: @precono_output)
            .compile(jobs.map do |job|
              { file: job.file, options: job.options }
            end)
            .map { |result| to_result(result) }
        end

        private

        def to_result(result)
          Result.new(file: result[:file],
                     errors: result[:errors],
                     diagnostics: result[:diagnostics] || [])
        end
      end
    end
  end
end
