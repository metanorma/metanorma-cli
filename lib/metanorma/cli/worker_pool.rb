# frozen_string_literal: true

require "fractor"
require "metanorma/cli/compiler"
require "metanorma/cli/precono_output"
require "metanorma/cli/progress"

module Metanorma
  module Cli
    # Ractor worker pool for document compiles.
    #
    # Opt-in: METANORMA_RACTOR_WORKERS=N (unset or 0 keeps the sequential
    # path). Each document is one Fractor::Work item. The worker binds its
    # own Metanorma::Context, compiles the document, and returns the
    # compiler errors.
    #
    # Streaming from the workers rides on fractor's side-channel ports:
    # every work item carries an :events port (stage boundaries from
    # Metanorma::Context#stage_reporter) and a :log port (a
    # Metanorma::Context::PortLogger), and the supervisor hands each
    # record to the supervisor.on_record callback, which feeds the
    # {Progress} renderer. fractor drains and closes those ports when the
    # work item completes; Fractor::Port is Ractor::Port on Ruby 4 and the
    # cross-version record port on Ruby 3.
    #
    # PDF rendering is serialized through one service thread of the main
    # Ractor because every Mn2pdf conversion launches a JVM: workers send
    # a Metanorma::Output::XslfoPdf::Job through one request port and block
    # on the job's reply port, so at most one JVM runs at a time while the
    # other workers keep compiling.
    #
    # The PDF lane's request/reply ports are Ruby 4 Ractor::Ports, so the
    # pool itself is gated on fractor's capability constant; older Rubies
    # keep the sequential compile path.
    class WorkerPool
      ENV_KEY = "METANORMA_RACTOR_WORKERS"
      TICK_SECS = 0.1
      JOIN_TIMEOUT = 5

      class << self
        def workers
          value = ENV.fetch(ENV_KEY, "0").to_i
          value.positive? ? value : 0
        end

        def enabled?
          enabled_for?(workers)
        end

        # Whether a pool of +workers+ Ractors can run in this process.
        def enabled_for?(workers)
          workers.positive? && Fractor::RUBY_4_0_OR_HIGHER &&
            ractor_gc_safe?
        end

        # Ruby on Windows before 4.1 hangs in GC while another Ractor
        # waits (ruby/ruby#21537): a GC in one Ractor blocks while a
        # second Ractor sleeps. Keep the pool off there; the sequential
        # path compiles the same documents.
        def ractor_gc_safe?
          return true unless windows?

          Gem::Version.new(RUBY_VERSION) >= Gem::Version.new("4.1.0")
        end

        def windows?
          /mswin|mingw|cygwin/.match?(RUBY_PLATFORM)
        end

        # Whether a run of +document_count+ documents belongs on the pool:
        # it pays off from the second document on, and only when the pool
        # is enabled at all. One document keeps the sequential path - no
        # Ractor boot cost for a single compile.
        def use_pool?(document_count, workers: self.workers)
          document_count > 1 && enabled_for?(workers)
        end
      end

      # One document compile job: file path, shareable compile options, the
      # shared serialized PDF service port, and per-job side-channel ports
      # (:events, :log, and :precono when --log-jsonl is on) streamed to the
      # supervisor's on_record callback.
      class CompileWork < Fractor::Work
        def initialize(file:, options:, pdf_service: nil, ports: nil,
                       precono: nil)
          super({ file: file, options: options, pdf_service: pdf_service,
                  precono: precono }, ports: ports)
        end

        def file
          input[:file]
        end

        def options
          input[:options]
        end

        def pdf_service
          input[:pdf_service]
        end

        def events_port
          ports[:events]
        end

        def log_port
          ports[:log]
        end

        # The side-channel port the worker's Precono log channels deliver
        # their Precono::LogEvent records to (nil without --log-jsonl).
        def precono_port
          ports[:precono]
        end

        # The Precono options of the job ({ diagnostics:, level: }), or nil
        # when neither --diagnostics-jsonl nor --log-jsonl is on.
        def precono_options
          input[:precono] || {}
        end

        # Minimum level for the worker's Precono log channels (--log-level).
        def precono_level
          precono_options[:level]
        end

        # Whether the worker sends back the compile's Precono diagnostics
        # with its result (--diagnostics-jsonl).
        def diagnostics?
          precono_options[:diagnostics] == true
        end
      end

      # Compiles one document in its Ractor.
      class CompileWorker < Fractor::Worker
        attr_reader :name

        # The Context lives only for one document: drop it after the job
        # (fractor lifecycle hook, runs inside the worker Ractor).
        def reset!
          Metanorma::Context.current = nil
        end

        def teardown
          reset!
        end

        def process(work)
          file = work.file
          events = work.events_port
          events << [:started, file, @name] if events
          errors = compile_document(work, events)
          work_result(work, errors)
        rescue Exception => e # rubocop:disable Lint/RescueException
          errors = ["#{e.class}: #{e.message}"]
          work_result(work, errors)
        ensure
          events << [:done, file, errors || []] if events
        end

        private

        def compile_document(work, events)
          @diagnostics = nil
          log_port = work.log_port
          Metanorma::Context.current = Metanorma::Context.new(
            logger: log_port && Metanorma::Context::PortLogger.new(log_port),
            pdf_service: work.pdf_service,
            stage_reporter: stage_reporter(events, work.file),
          )
          configure_precono_log(work)
          compile_document_errors(work)
        end

        # --log-jsonl: the worker's Precono channels deliver their
        # Precono::LogEvent records to the side-channel port the pool
        # supervisor streams to the log file.
        def configure_precono_log(work)
          port = work.precono_port
          return unless port

          Metanorma::Cli::PreconoOutput.configure_log(port, work.precono_level)
        end

        def compile_document_errors(work)
          options = mutable_options(work.options)
          unless work.diagnostics?
            return Metanorma::Cli::Compiler.compile(work.file, options)
          end

          compiler = Metanorma::Cli::Compiler.new(work.file, options)
          begin
            compiler.compile
          ensure
            @diagnostics = Array(compiler.diagnostics).map(&:to_h)
          end
        end

        def work_result(work, errors)
          payload = { file: work.file, errors: errors }
          payload[:diagnostics] = Array(@diagnostics) if work.diagnostics?
          Fractor::WorkResult.new(result: payload, work: work)
        end

        def stage_reporter(events, file)
          return nil unless events

          lambda do |name, phase, secs = nil, ok = true|
            events << [:stage, file, name.to_s, phase, secs, ok]
          end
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

      def initialize(workers: self.class.workers, progress: nil,
                     io: nil, env: ENV,
                     precono_output: nil)
        @workers = workers
        @progress_mode = progress
        @io = io
        @env = env
        @precono_output = precono_output
        @result_diagnostics = {}
      end

      # @param jobs [Array<Hash>] each { file: String, options: Hash }
      # @return [Array<Hash>] [{ file:, errors: }, ...] in job order
      def compile(jobs)
        return [] if jobs.empty?

        @result_diagnostics = {}
        files = jobs.map { |job| job[:file].to_s }
        progress = Progress.build(mode: @progress_mode, io: @io, env: @env)
        run_monitored(jobs, files, progress)
      end

      private

      def run_monitored(jobs, files, progress)
        run = prepare_run(jobs, files, progress)
        results = {}
        begin
          results = run_pool(run[:works], progress, run[:logs])
        ensure
          clean_run(run)
          finish_run(run, progress, jobs, files, results)
        end
        finalize_results(files, results)
      end

      def finalize_results(files, results)
        ordered_results(files, results)
      end

      def finish_run(run, progress, jobs, files, results)
        progress.finish(build_summary(jobs, files, results, run[:logs],
                                      monotonic - run[:started]))
      end

      def prepare_run(jobs, files, progress)
        started = monotonic
        requests = Ractor::Port.new
        service = start_pdf_service(requests, progress)
        works = compile_works(jobs, files, requests)
        progress.start(total: files.size, workers: @workers, files: files)
        { started: started, requests: requests, service: service,
          works: works, ticker: start_ticker(progress), logs: new_logs }
      rescue Exception # rubocop:disable Lint/RescueException
        stop_pdf_service(requests, service) if service
        raise
      end

      def new_logs
        Hash.new { |hash, key| hash[key] = [] }
      end

      def clean_run(run)
        stop_pdf_service(run[:requests], run[:service])
        stop_ticker(run[:ticker])
      end

      # [{ file:, errors:, diagnostics?: }, ...] in job order. The
      # per-document diagnostics ride on the results when --diagnostics-jsonl
      # is on; the compile Runner hands them to the Precono output.
      def ordered_results(files, results)
        files.map do |file|
          result = { file: file, errors: results.fetch(file, []) }
          if precono_diagnostics?
            result[:diagnostics] = @result_diagnostics[file] || []
          end
          result
        end
      end

      def compile_works(jobs, files, pdf_requests)
        jobs.each_with_index.map do |job, index|
          file = files[index]
          CompileWork.new(file: file,
                          options: shareable_options(job[:options]),
                          pdf_service: pdf_requests,
                          ports: compile_work_ports,
                          precono: precono_work_options)
        end
      end

      # The shareable Precono job options ({ diagnostics:, level: }), or nil
      # when neither jsonl output is requested.
      def precono_work_options
        return nil unless precono_diagnostics? || precono_log?

        Ractor.make_shareable({ diagnostics: precono_diagnostics?,
                                level: precono_worker_level })
      end

      # The per-job side-channel ports: stage events and log records
      # always, the Precono log-event port only with --log-jsonl.
      def compile_work_ports
        ports = { events: Fractor::Port.new, log: Fractor::Port.new }
        ports[:precono] = Fractor::Port.new if precono_log?
        ports
      end

      def precono_diagnostics?
        @precono_output&.diagnostics? == true
      end

      def precono_log?
        @precono_output&.log? == true
      end

      def precono_worker_level
        precono_log? ? @precono_output.worker_log_level : nil
      end

      def run_pool(works, progress, logs)
        supervisor = build_supervisor(progress, logs)
        supervisor.add_work_items(works)
        supervisor.run
        collect_results(supervisor)
      end

      def build_supervisor(progress, logs)
        supervisor = Fractor::Supervisor.new(
          worker_pools: [{ worker_class: CompileWorker,
                           num_workers: @workers }],
        )
        supervisor.on_record do |work, name, record|
          record_progress(work, name, record, progress, logs)
        end
        supervisor
      end

      def collect_results(supervisor)
        results = {}
        collect_result_values(supervisor.results.results, results)
        collect_errors(supervisor.results.errors, results)
        results
      end

      def collect_result_values(items, results)
        items.each do |result|
          value = result.result
          results[value[:file]] = value[:errors]
          if precono_diagnostics?
            @result_diagnostics[value[:file]] = value[:diagnostics] || []
          end
        end
      end

      def collect_errors(items, results)
        items.each do |result|
          file = result.work&.file or next
          results[file] = [result.error.to_s]
        end
      end

      def record_progress(work, name, record, progress, logs)
        case name
        when :events then progress.record(record)
        when :log then record_log(work.input[:file], record, progress, logs)
        when :precono then record_precono_log(record)
        end
      end

      # A Precono::LogEvent streamed from a worker's Precono log channels
      # (--log-jsonl): append it to the log file.
      def record_precono_log(record)
        @precono_output&.add_log_event(record)
      end

      def record_log(file, record, progress, logs)
        severity = record[1]
        message = record[2]
        logs[file] << [severity, message]
        progress.log(file, severity, message)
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
        join_thread(control[:thread])
      end

      # A helper thread that does not stop within the timeout is killed:
      # a wedged sibling must never keep the CLI process alive.
      def join_thread(thread)
        thread.join(JOIN_TIMEOUT) || thread.kill
      rescue StandardError
        nil
      end

      # The single serialized PDF lane: one thread of the main Ractor
      # consumes XslfoPdf::Job requests from the request port in FIFO
      # order, replies on each job's reply port, and feeds the progress
      # renderer with :pdf_start / :pdf_done events. Workers hand the job
      # over and block on their reply port, so at most one JVM runs at a
      # time.
      #
      # A thread rather than a Ractor: Mn2pdf::Jvm reads constants that
      # are not Ractor-shareable (DEFAULT_JAVA_OPTS, RbConfig::CONFIG).
      def start_pdf_service(requests, progress)
        require "mn2pdf"
        require "stringio"
        Thread.new do
          loop do
            job = next_pdf_job(requests)
            break if job.nil? || job == :stop

            serve_pdf_job(progress, job)
          end
        end
      end

      def next_pdf_job(requests)
        requests.receive
      rescue Ractor::ClosedError
        nil
      end

      # rubocop:disable Lint/RescueException
      def serve_pdf_job(progress, job)
        progress.record([:pdf_start, job.label])
        started = monotonic
        result = convert_pdf(job)
        report_pdf_done(progress, job, started, result)
        job.reply.send(result)
      rescue Exception => e
        job&.reply&.send([:error, "#{e.class}: #{e.message}"])
      end

      def report_pdf_done(progress, job, started, result)
        progress.record([:pdf_done, job.label, monotonic - started,
                         result.first == :ok])
      end

      # Mn2pdf prints the java command line to stdout; keep the live
      # progress display clean while the conversion runs.
      def convert_pdf(job)
        with_silenced_output do
          Mn2pdf.convert(job.url_path, job.output_path, job.xsl_stylesheet,
                         job.options)
          [:ok]
        end
      rescue Exception => e
        [:error, "#{e.class}: #{e.message}"]
      end

      def with_silenced_output
        saved_stdout = $stdout
        saved_stderr = $stderr
        $stdout = StringIO.new
        $stderr = StringIO.new
        yield
      ensure
        $stdout = saved_stdout
        $stderr = saved_stderr
      end
      # rubocop:enable Lint/RescueException

      def stop_pdf_service(requests, service)
        begin
          requests.send(:stop)
        rescue StandardError
          nil
        end
        join_thread(service)
      end

      def build_summary(jobs, files, results, logs, elapsed)
        {
          results: ordered_results(files, results),
          elapsed: elapsed,
          workers: @workers,
          logs: logs,
          artifacts: artifacts_map(jobs, files),
        }
      end

      def artifacts_map(jobs, files)
        files.each_with_index.to_h do |file, index|
          [file, artifacts_for(file, jobs[index][:options])]
        end
      end

      def artifacts_for(file, options)
        options = symbolize_options(options || {})
        dir = options[:output_dir] || File.dirname(file)
        base = File.basename(file, ".*")
        artifact_paths(file, dir, base).select { |_, path| File.exist?(path) }
      end

      def artifact_paths(file, dir, base)
        [["diagnostics", File.join(dir, "#{base}.diagnostics.json")],
         ["log", File.join(File.dirname(file), "#{base}.asciidoc.log.txt")]]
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
        return shareable_hash(value) if value.is_a?(Hash)
        return value.map { |item| shareable_value(item) } if value.is_a?(Array)
        return value.dup if value.is_a?(String)

        shareable_atomic(value)
      end

      def shareable_hash(hash)
        hash.each_with_object({}) do |(key, item), acc|
          acc[shareable_value(key)] = shareable_value(item)
        end
      end

      def shareable_atomic(value)
        case value
        when Symbol, Numeric, true, false, nil then value
        else value.to_s
        end
      end

      def monotonic
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end
