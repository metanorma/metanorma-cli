# frozen_string_literal: true

require_relative "result"

module Metanorma
  module Cli
    module Compile
      # In-process executor: compiles the jobs one by one in this Ractor,
      # emitting the same :started / :done progress events as the pool.
      class SequentialExecutor
        WORKER_NAME = "sequential"

        attr_reader :workers, :compiler

        def initialize(compiler: Compiler)
          @compiler = compiler
          @workers = 1
        end

        # @param jobs [Array<Job>]
        # @param progress [#record, nil] progress renderer
        # @return [Array<Result>] in job order
        def compile(jobs, progress: nil)
          jobs.map { |job| compile_job(job, progress) }
        end

        private

        def compile_job(job, progress) # rubocop:disable Metrics/MethodLength
          progress&.record([:started, job.file, WORKER_NAME])
          errors = []
          diagnostics = []
          begin
            errors, diagnostics = compile_errors(job)
          rescue Exception => e # rubocop:disable Lint/RescueException
            errors = [e.message.to_s]
            raise
          ensure
            progress&.record([:done, job.file, errors])
          end
          Result.new(file: job.file, errors: errors,
                     diagnostics: diagnostics)
        end

        # Without --diagnostics-jsonl the class-level compile entry point
        # is used (the historical single-document path); with it the
        # compiler instance exposes its Precono diagnostics.
        def compile_errors(job)
          unless job.options.diagnostics?
            return [@compiler.compile(job.file, job.options), []]
          end

          compiler = @compiler.new(job.file, job.options)
          begin
            errors = compiler.compile
          ensure
            diagnostics = compiler.diagnostics
          end
          [errors, diagnostics]
        end
      end
    end
  end
end
