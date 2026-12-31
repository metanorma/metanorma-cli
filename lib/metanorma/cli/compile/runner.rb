# frozen_string_literal: true

require_relative "../compile_options"
require_relative "../errors"
require_relative "../precono_output"
require_relative "job"
require_relative "result"
require_relative "executor"
require_relative "mko_exporter"

module Metanorma
  module Cli
    module Compile
      # Owns one compile run: options -> jobs, executor selection, Precono
      # output start/finish, progress renderer build/start/finish, error
      # aggregation (every error raised once as
      # Errors::CompilationError) and diagnostics collection.
      class Runner
        TICK_SECS = 0.1
        JOIN_TIMEOUT = 5

        attr_reader :options

        # @param options [CompileOptions, Hash] the run's resolved options
        # @param executor [Executor, nil] injected executor (unit specs)
        # @param compiler [#compile, nil] injected compiler for the
        #   sequential executor
        # @param precono_output [PreconoOutput, nil]
        # @param io [IO, nil] progress output (defaults to the CLI output)
        # @param env [Hash] environment for progress mode detection
        # @param workers [Integer, nil] worker count override
        def initialize(options = {}, executor: nil, compiler: Compiler, # rubocop:disable Metrics/ParameterLists
                       precono_output: nil, io: nil, env: ENV,
                       workers: nil)
          @options = CompileOptions.from(options)
          @executor = executor
          @compiler = compiler
          @precono_output = precono_output
          @io = io
          @env = env
          @workers = workers
        end

        # Compile +documents+ with this runner's options.
        # @return [Array<Result>]
        def run(documents)
          run_jobs(build_jobs(documents))
        end

        # Build the run's jobs from the document list.
        def build_jobs(documents)
          Array(documents).map do |file|
            Job.new(file: file, options: options)
          end
        end

        # Execute prebuilt jobs (used by `site generate`, whose per-file
        # options differ).
        # @return [Array<Result>]
        def run_jobs(jobs) # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
          return [] if jobs.empty?

          jobs.each { |job| MkoExporter.check!(job.options.extensions) }
          precono = @precono_output || PreconoOutput.new(options)
          precono.start
          results = []
          begin
            results = execute(jobs, precono)
            results.each do |result|
              precono.add_diagnostics(result.diagnostics)
            end
          ensure
            precono.finish
          end
          raise_errors(results)
          results
        end

        private

        def execute(jobs, precono) # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
          executor = @executor || Executor.for(
            jobs, workers: @workers || WorkerPool.workers,
                  precono_output: precono, compiler: @compiler
          )
          progress = Progress.build(mode: nil, io: @io, env: @env)
          files = jobs.map(&:file)
          started = monotonic
          results = []
          progress.start(total: files.size, workers: executor.workers,
                         files: files)
          ticker = start_ticker(progress)
          begin
            results = executor.compile(jobs, progress: progress)
          ensure
            stop_ticker(ticker)
            progress.finish(
              summary_for(jobs, results, monotonic - started,
                          executor.workers),
            )
          end
          results
        end

        def raise_errors(results)
          errors = results.flat_map(&:errors)
          raise Errors::CompilationError, errors if errors.any?
        end

        def summary_for(jobs, results, elapsed, workers)
          {
            results: results.map(&:to_summary),
            elapsed: elapsed,
            workers: workers,
            logs: Hash.new { |hash, key| hash[key] = [] },
            artifacts: artifacts_map(jobs),
          }
        end

        def artifacts_map(jobs)
          jobs.to_h do |job|
            [job.file,
             artifacts_for(job.file, job.options.to_engine_options)]
          end
        end

        def artifacts_for(file, options)
          dir = options[:output_dir] || File.dirname(file)
          base = File.basename(file, ".*")
          artifact_paths(file, dir, base)
            .select { |_, path| File.exist?(path) }
        end

        def artifact_paths(file, dir, base)
          [["diagnostics", File.join(dir, "#{base}.diagnostics.json")],
           ["log", File.join(File.dirname(file),
                             "#{base}.asciidoc.log.txt")]]
        end

        def start_ticker(progress)
          return nil unless progress.live?

          control = { mutex: Mutex.new, cond: ConditionVariable.new,
                      stopped: false }
          control[:thread] = Thread.new { tick_loop(progress, control) }
          control
        end

        def tick_loop(progress, control)
          control[:mutex].synchronize do
            until control[:stopped]
              control[:cond].wait(control[:mutex], TICK_SECS)
              progress.tick
            end
          end
        end

        def stop_ticker(control)
          return unless control

          control[:mutex].synchronize do
            control[:stopped] = true
            control[:cond].signal
          end
          control[:thread].join(JOIN_TIMEOUT) || control[:thread].kill
        rescue StandardError
          nil
        end

        def monotonic
          Process.clock_gettime(Process::CLOCK_MONOTONIC)
        end
      end
    end
  end
end
