# frozen_string_literal: true

module Metanorma
  module Cli
    module Compile
      # Compiles the jobs in-process, one after the other, in the main
      # Ractor: no Ractor boot cost, the right executor for a single
      # document or when the worker pool is disabled.
      #
      # Emits the same progress events as the pool executor. The progress
      # renderer is built when a progress mode is asked for explicitly
      # through METANORMA_PROGRESS (the pool path builds its own renderer
      # by default); without it the sequential path prints nothing extra.
      class SequentialExecutor
        def initialize(compiler_class: Compiler, env: ENV,
                       diagnostics: false)
          @compiler_class = compiler_class
          @env = env
          @diagnostics = diagnostics
        end

        # @return [Array<Result>] in job order
        def compile(jobs)
          return [] if jobs.empty?

          renderer = start_progress(jobs)
          started = monotonic
          results = []
          begin
            jobs.each { |job| results << compile_job(job, renderer) }
          ensure
            finish_progress(renderer, results, started)
          end
          results
        end

        private

        def progress_requested?
          !@env["METANORMA_PROGRESS"].to_s.strip.empty?
        end

        def progress_renderer
          return nil unless progress_requested?

          Progress.build(env: @env)
        end

        def start_progress(jobs)
          renderer = progress_renderer
          renderer&.start(total: jobs.size, workers: 1, files: jobs.map(&:file))
          renderer
        end

        def compile_job(job, renderer)
          renderer&.record([:started, job.file, "sequential"])
          errors, diagnostics = safe_compile(job)
          Result.new(file: job.file, errors: errors, diagnostics: diagnostics)
        ensure
          renderer&.record([:done, job.file, errors || []])
        end

        def safe_compile(job)
          errors, diagnostics = compile_errors(job)
          [Array(errors), diagnostics]
        rescue Errors::CompilationError => e
          [e.errors, []]
        end

        # Precono diagnostics are collected only when the run asked for
        # them (--diagnostics-jsonl); the plain compile path keeps the
        # single Compiler.compile entry point.
        def compile_errors(job)
          if @diagnostics
            @compiler_class.compile_with_diagnostics(job.file, job.options)
          else
            [@compiler_class.compile(job.file, job.options), []]
          end
        end

        def finish_progress(renderer, results, started)
          return unless renderer

          renderer.finish(progress_summary(results, started))
        end

        def progress_summary(results, started)
          {
            results: results.map do |result|
              { file: result.file, errors: result.errors }
            end,
            elapsed: monotonic - started,
            workers: 1,
            logs: {},
            artifacts: {},
          }
        end

        def monotonic
          Process.clock_gettime(Process::CLOCK_MONOTONIC)
        end
      end
    end
  end
end
