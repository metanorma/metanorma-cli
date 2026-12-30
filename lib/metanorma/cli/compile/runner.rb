# frozen_string_literal: true

module Metanorma
  module Cli
    module Compile
      # The compile pipeline: turns documents/options into Jobs, hands them
      # to the selected executor, collects the Precono diagnostics in
      # document order, and raises the combined CompilationError when any
      # job failed. Command#compile, SiteGenerator and Collection all go
      # through this class.
      class Runner
        attr_reader :workers, :precono_output, :compiler_class

        def initialize(precono_output: nil, workers: WorkerPool.workers,
                       compiler_class: Compiler)
          @precono_output = precono_output
          @workers = workers
          @compiler_class = compiler_class
        end

        # Compile +documents+ (paths) with +options+ (a CompileOptions or
        # resolved options hash). Raises Errors::CompilationError when any
        # document returned errors.
        #
        # @return [Array<Result>]
        def compile_documents(documents, options)
          results = run(self.class.jobs_for(documents, options))
          raise_errors(results)
          results
        end

        # Run already built jobs; errors are returned as Result#errors, not
        # raised, so callers can choose their error type.
        #
        # @return [Array<Result>]
        def run(jobs)
          return [] if jobs.empty?

          results = executor_for(jobs).compile(jobs)
          collect_diagnostics(results)
          results
        end

        # Build the Jobs for +documents+; the options travel in their
        # resolved CLI spelling and each Compiler normalizes them through
        # CompileOptions (the single translation table).
        def self.jobs_for(documents, options)
          compile_options = if options.is_a?(CompileOptions)
                              options
                            else
                              CompileOptions.from(options)
                            end
          cli_options = compile_options.to_h
          Array(documents).map do |document|
            Job.new(file: document, options: cli_options)
          end
        end

        private

        def executor_for(jobs)
          Executor.for(
            jobs.size,
            workers: workers,
            precono_output: precono_output,
            compiler_class: compiler_class,
          )
        end

        def collect_diagnostics(results)
          return unless precono_output&.diagnostics?

          results.each do |result|
            precono_output.add_diagnostics(result.diagnostics)
          end
        end

        def raise_errors(results)
          errors = results.flat_map(&:errors)
          raise Errors::CompilationError, errors unless errors.empty?
        end
      end
    end
  end
end
