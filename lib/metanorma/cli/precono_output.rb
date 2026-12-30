# frozen_string_literal: true

require "json"
require "metanorma/cli/errors"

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
      LEVELS = %w[trace debug info warn error fatal].freeze
      DEFAULT_LEVEL = "info"

      # A Precono sink that writes events at or above +level+ to an IO as
      # JSON Lines (one Precono::LogEvent per line).
      class LogFileHandler
        def initialize(io, level = DEFAULT_LEVEL)
          @io = io
          @level = level
        end

        def call(event)
          return nil if rank(event.level) < rank(@level)

          @io.puts(JSON.generate(event.respond_to?(:to_h) ? event.to_h : event))
          nil
        end

        private

        def rank(level)
          LEVELS.index(level.to_s) || 0
        end
      end

      attr_reader :diagnostics_path, :log_path, :log_level

      def initialize(options = {})
        @diagnostics_path = path_option(options, :diagnostics_jsonl)
        @log_path = path_option(options, :log_jsonl)
        @log_level = level_option(options)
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

      # Open the log file and wire the main Ractor's Precono channels to
      # it. No-op without --log-jsonl.
      def start
        return self unless log?

        @previous_configuration = current_log_configuration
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
          provider_channel_names.each do |name|
            config.channel(name).level = level
          end
          config.channel("*").add_sink(sink_handler(sink, level))
        end
      end

      # The channels the metanorma stack declares (metanorma.*, relaton.*):
      # the --log-level applies to them. The CLI channels keep their own
      # console level so CLI messages are not silenced by --log-level.
      def self.provider_channel_names
        Metanorma::Log.channels.map(&:name)
          .reject { |name| name.start_with?("metanorma_cli") }
      end

      def self.sink_handler(sink, level)
        sink.is_a?(IO) ? LogFileHandler.new(sink, level) : sink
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

      # Write the accumulated diagnostics and restore the log configuration
      # that was in place before #start (the CLI console sink and any host
      # configuration survive); always closes the log file.
      def finish
        write_diagnostics if diagnostics?
        restore_log_configuration if @log_configured && defined?(Metanorma::Log)
      ensure
        close_log
      end

      private

      def current_log_configuration
        defined?(Metanorma::Log) ? Metanorma::Log.configuration : nil
      end

      def restore_log_configuration
        previous = @previous_configuration
        return Metanorma::Log.reset! if previous.nil?

        Metanorma::Log.configure do |config|
          config.reset!
          restore_channels(config, previous)
          config.sinks = previous.sinks
        end
      end

      def restore_channels(config, previous)
        previous.channel_levels.each do |pattern, level|
          config.channel(pattern).level = level
        end
        previous.channel_sinks.each do |pattern, sinks|
          config.channel(pattern).sinks = sinks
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

      def path_option(options, key)
        value = options[key] || options[key.to_s]
        value = value.to_s.strip
        value.empty? ? nil : value
      end

      def level_option(options)
        value = (options[:log_level] || options["log_level"])
          .to_s.strip.downcase
        return DEFAULT_LEVEL if value.empty?

        value = "warn" if value == "warning"
        unless LEVELS.include?(value)
          raise Errors::InvalidArgumentsError,
                "Unknown --log-level #{value.inspect}: expected one " \
                "of #{LEVELS.join(', ')}"
        end
        value
      end
    end
  end
end
