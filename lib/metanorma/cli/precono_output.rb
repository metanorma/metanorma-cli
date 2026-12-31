# frozen_string_literal: true

require "json"
require "metanorma/cli/errors"
require "metanorma/cli/compile_options"

module Metanorma
  module Cli
    # Machine-readable Precono output for a compile run:
    #
    # * +--diagnostics-jsonl FILE+ writes every document's Precono
    #   diagnostics (Metanorma::Compile#diagnostics) as JSON Lines: one
    #   Precono::Diagnostic object per line, in document order;
    # * +--log-jsonl FILE+ turns the Precono log channels on at
    #   +--log-level+ (default: info) and writes every emitted
    #   Precono::LogEvent as one JSON line.
    #
    # In the main Ractor the sink is the open log file itself: a
    # Metanorma::Log::ChannelLogger writes a JSON line to any IO. Worker
    # Ractors cannot share an IO, so each worker's channels deliver their
    # LogEvents to a side-channel port that the worker pool feeds back to
    # {#add_log_event}. Without the options nothing is configured and a
    # compile behaves as before.
    class PreconoOutput
      LEVELS = CompileOptions::LOG_LEVELS
      DEFAULT_LEVEL = CompileOptions::DEFAULT_LOG_LEVEL

      attr_reader :diagnostics_path, :log_path, :log_level

      def initialize(options = {})
        @options = CompileOptions.from(options)
        @diagnostics_path = @options.diagnostics_jsonl
        @log_path = @options.log_jsonl
        @log_level = @options.log_level
        @diagnostics = []
        @log_io = nil
        @log_configured = false
      end

      def diagnostics?
        !@diagnostics_path.nil?
      end

      def log?
        !@log_path.nil?
      end

      def enabled?
        diagnostics? || log?
      end

      # Open the log file and wire the Main Ractor's Precono channels to
      # it. No-op without --log-jsonl.
      def start
        return self unless log?

        @log_io = File.open(@log_path, "w")
        self.class.configure_log(@log_io, @log_level)
        @log_configured = true
        self
      end

      # The minimum level the worker pool applies to its workers' Precono
      # channels (nil without --log-jsonl).
      def worker_log_level
        log? ? @log_level : nil
      end

      # Wire the Precono log channels of the current Ractor to +sink+ at
      # +level+. +sink+ is anything a Metanorma::Log::ChannelLogger
      # delivers to: an IO in the main Ractor, or a side-channel port
      # (Fractor::Port / Ractor::Port) in a worker Ractor streaming its
      # Precono::LogEvent records to the pool supervisor.
      def self.configure_log(sink, level = DEFAULT_LEVEL)
        return unless defined?(Metanorma::Log)

        Metanorma::Log.configure do |config|
          config.channel("*").level = level
          config.channel("*").add_sink(sink)
        end
      end

      # Append a CLI diagnostic (CLI_* code) to the run's diagnostics
      # file when --diagnostics-jsonl named one.
      def self.append_diagnostic(options, diagnostic)
        return unless options && diagnostic

        path = CompileOptions.from(options).diagnostics_jsonl
        return unless path

        File.open(path, "a") do |io|
          io.puts(JSON.generate(diagnostic.to_h))
        end
      end

      # Collect one document's Precono diagnostics (Precono::Diagnostic
      # records or their Hash form) for writing at the end of the run.
      def add_diagnostics(records)
        return self unless diagnostics?

        Array(records).each { |record| @diagnostics << diagnostic_line(record) }
        self
      end

      # Append one Precono::LogEvent (streamed from a worker) to the log
      # file.
      def add_log_event(event)
        return self unless log? && @log_io

        @log_io.puts(event_json(event))
        self
      end

      def add_log_events(events)
        Array(events).each { |event| add_log_event(event) }
        self
      end

      # Write the accumulated diagnostics and restore the CLI's Precono
      # log configuration; always closes the log file.
      def finish
        write_diagnostics if diagnostics?
        restore_log_configuration
      ensure
        close_log
      end

      private

      def restore_log_configuration
        return unless @log_configured

        if defined?(Metanorma::Cli::Log)
          Metanorma::Cli::Log.install!
        elsif defined?(Metanorma::Log)
          Metanorma::Log.reset!
        end
      end

      def write_diagnostics
        File.open(@diagnostics_path, "w") do |io|
          @diagnostics.each { |line| io.puts(line) }
        end
      end

      def diagnostic_line(record)
        hash = record.is_a?(Hash) ? record : record.to_h
        JSON.generate(hash)
      end

      def event_json(event)
        JSON.generate(event.respond_to?(:to_h) ? event.to_h : event)
      end

      def close_log
        @log_io&.close
        @log_io = nil
        @log_configured = false
      end
    end
  end
end
