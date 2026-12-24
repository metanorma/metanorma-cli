# frozen_string_literal: true

require "fractor"
require "metanorma/cli/compiler"
require "metanorma/cli/ui"

module Metanorma
  module Cli
    # Ractor worker pool for document compiles.
    #
    # Opt-in: METANORMA_RACTOR_WORKERS=N (unset or 0 keeps the sequential
    # path). Each document is one Fractor::Work item. The worker binds its own
    # Metanorma::Context, with a Metanorma::Context::PortLogger on the
    # document's Ractor::Port, compiles the document, and returns the
    # compiler errors. The main Ractor drains each document's port and prints
    # its log records.
    class WorkerPool
      ENV_KEY = "METANORMA_RACTOR_WORKERS"

      class << self
        def workers
          value = ENV.fetch(ENV_KEY, "0").to_i
          value.positive? ? value : 0
        end

        def enabled?
          workers.positive?
        end
      end

      # One document compile job: file path, shareable compile options, and
      # the document's log port.
      class CompileWork < Fractor::Work
        def initialize(file:, options:, port:)
          super({ file: file, options: options, port: port })
        end

        def file
          input[:file]
        end

        def options
          input[:options]
        end

        def port
          input[:port]
        end
      end

      # Compiles one document in its Ractor.
      class CompileWorker < Fractor::Worker
        def process(work)
          Metanorma::Context.current = Metanorma::Context.new(
            logger: Metanorma::Context::PortLogger.new(work.port),
          )
          errors = Metanorma::Cli::Compiler.compile(
            work.file, mutable_options(work.options),
          )
          Fractor::WorkResult.new(
            result: { file: work.file, errors: errors },
            work: work,
          )
        rescue Exception => e # rubocop:disable Lint/RescueException
          Fractor::WorkResult.new(
            result: { file: work.file, errors: ["#{e.class}: #{e.message}"] },
            work: work,
          )
        end

        # The job's options are shareable (deep-frozen); the compiler
        # consumes and mutates its options hash.
        def mutable_options(value)
          case value
          when Hash
            value.each_with_object({}) do |(key, item), acc|
              acc[key] = mutable_options(item)
            end
          when Array then value.map { |item| mutable_options(item) }
          when String then value.dup
          else value
          end
        end
      end

      def initialize(workers: self.class.workers)
        @workers = workers
      end

      # @param jobs [Array<Hash>] each { file: String, options: Hash }
      # @return [Array<Hash>] [{ file:, errors: }, ...] in job order
      def compile(jobs)
        return [] if jobs.empty?

        ports = jobs.to_h { |job| [job[:file].to_s, Ractor::Port.new] }
        works = jobs.map do |job|
          file = job[:file].to_s
          CompileWork.new(file: file,
                          options: shareable_options(job[:options]),
                          port: ports.fetch(file))
        end
        results = run_pool(works)
        drain_ports(ports)
        jobs.map do |job|
          file = job[:file].to_s
          { file: file, errors: results.fetch(file, []) }
        end
      end

      private

      def run_pool(works)
        supervisor = Fractor::Supervisor.new(
          worker_pools: [{ worker_class: CompileWorker,
                           num_workers: @workers }],
        )
        supervisor.add_work_items(works)
        supervisor.run

        results = {}
        supervisor.results.results.each do |result|
          value = result.result
          results[value[:file]] = value[:errors]
        end
        supervisor.results.errors.each do |result|
          file = result.work&.file or next
          results[file] = [result.error.to_s]
        end
        results
      end

      # Close and drain every document's port, printing the log records the
      # workers sent (PortLogger: [:log, severity, message]).
      def drain_ports(ports)
        ports.each_value do |port|
          port.close
          loop do
            msg = port.receive
            msg.is_a?(Array) && msg.first == :log or next
            UI.say("[#{msg[1].to_s.downcase}] #{msg[2]}")
          end
        rescue Ractor::ClosedError
          nil
        end
      end

      def shareable_options(options)
        Ractor.make_shareable(
          shareable_value(symbolize_options(options || {})),
        )
      end

      # CLI option hashes are keyed by string (Thor); the compiler expects
      # symbol keys.
      def symbolize_options(options)
        options.each_with_object({}) do |(key, value), acc|
          acc[key.to_sym] = value
        end
      end

      def shareable_value(value)
        case value
        when Hash
          value.each_with_object({}) do |(key, item), acc|
            acc[shareable_value(key)] = shareable_value(item)
          end
        when Array then value.map { |item| shareable_value(item) }
        when String then value.dup
        when Symbol, Numeric, true, false, nil then value
        else value.to_s
        end
      end
    end
  end
end
