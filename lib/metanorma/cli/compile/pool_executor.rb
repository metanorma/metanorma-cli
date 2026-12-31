# frozen_string_literal: true

require_relative "result"
require_relative "../worker_pool"
require_relative "../flavor_seal"

module Metanorma
  module Cli
    module Compile
      # Ractor pool executor: hands the jobs to the Fractor worker pool
      # (WorkerPool stays the internal transport detail) and returns the
      # same Result values as the sequential executor.
      class PoolExecutor
        attr_reader :workers

        def initialize(workers: WorkerPool.workers, precono_output: nil,
                       pool: nil, sealer: nil, flavor_loader: nil)
          @workers = workers
          @precono_output = precono_output
          @pool = pool
          @sealer = sealer
          @flavor_loader = flavor_loader
        end

        # @param jobs [Array<Job>]
        # @param progress [#record, nil] progress renderer
        # @return [Array<Result>] in job order
        def compile(jobs, progress: nil)
          return [] if jobs.empty?

          load_flavors
          seal(flavors_for(jobs))
          results = pool.compile(pool_jobs(jobs), progress: progress)
          results.map { |result| to_result(result) }
        end

        private

        def pool
          @pool || WorkerPool.new(workers: @workers,
                                  precono_output: @precono_output)
        end

        def load_flavors
          return @flavor_loader.call if @flavor_loader

          Metanorma::Cli.load_flavors
        end

        def seal(flavors)
          return @sealer.call(flavors) if @sealer

          FlavorSeal.seal!(flavors)
        end

        # The jobs cross into worker Ractors as plain, shareable option
        # hashes in the engine spelling.
        def pool_jobs(jobs)
          jobs.map do |job|
            { file: job.file, options: job.options.to_engine_options }
          end
        end

        def flavors_for(jobs)
          jobs.filter_map { |job| job.options[:type] }.uniq
        end

        def to_result(result)
          Result.new(file: result[:file], errors: result[:errors],
                     diagnostics: result[:diagnostics] || [])
        end
      end
    end
  end
end
