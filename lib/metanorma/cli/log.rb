# frozen_string_literal: true

require "precono"
require "metanorma/log"
require_relative "errors"

module Metanorma
  module Cli
    # The CLI's Precono provider and logger.
    #
    # Every user-facing CLI message is a Precono::LogEvent on a CLI
    # channel (metanorma.cli, metanorma.cli.progress) dispatched through
    # the shared Metanorma::Log core (Configuration, ChannelLogger) to the
    # console sink and to any configured sink (--log-jsonl). CLI errors
    # map to Precono::Diagnostic records with CLI_* codes and flow through
    # --diagnostics-jsonl with the compile diagnostics.
    module Log
      SOURCE = "metanorma_cli"
      CHANNEL = "metanorma.cli"
      PROGRESS_CHANNEL = "metanorma.cli.progress"
      CHANNELS = [CHANNEL, PROGRESS_CHANNEL].freeze
      CODE_PREFIXES = %w[CLI_].freeze
      CONSOLE_PATTERN = "#{CHANNEL}*".freeze

      # CLI error class -> Precono diagnostic code.
      ERROR_CODES = {
        Errors::FileNotFoundError => "CLI_FILE_NOT_FOUND",
        Errors::CollectionManifestError => "CLI_COLLECTION_MANIFEST",
        Errors::EmptyFileListError => "CLI_EMPTY_FILE_LIST",
        Errors::InvalidManifestFileError => "CLI_INVALID_MANIFEST",
        Errors::DuplicateTemplateError => "CLI_DUPLICATE_TEMPLATE",
        Errors::InvalidArgumentsError => "CLI_INVALID_ARGUMENTS",
        Errors::MkoExporterError => "CLI_MKO_EXPORTER",
        Errors::CompilationError => "CLI_COMPILATION_ERROR",
        Errors::FatalCompilationError => "CLI_FATAL_COMPILATION",
      }.freeze

      # Precono profile ids/sources allow [a-z][a-z0-9_]* and a profile
      # owns the channels under its name; the CLI channels live under
      # the metanorma namespace (metanorma.cli*), so the profile is named
      # "metanorma" while its source is the CLI's own metanorma_cli.
      PROFILE = Precono::DeepFreeze.call(
        {
          "profile" => "metanorma",
          "profile_version" => "0.1.0",
          "schema_version" => Precono::SCHEMA_VERSION,
          "source" => SOURCE,
          "description" => "Metanorma CLI messages and compile progress.",
          "code_prefixes" => CODE_PREFIXES,
          "channels" => [
            {
              "name" => CHANNEL,
              "level" => "info",
              "source" => SOURCE,
              "description" =>
                "Metanorma CLI messages, warnings and errors.",
            },
            {
              "name" => PROGRESS_CHANNEL,
              "level" => "info",
              "source" => SOURCE,
              "description" => "Metanorma CLI compile progress lines.",
            },
          ],
        },
      )

      # Renders CLI events as plain lines: trace/debug/info to stdout,
      # warn/error/fatal to stderr. The streams are resolved at call time
      # so redirected $stdout/$stderr are honoured.
      class ConsoleHandler
        STDOUT_LEVELS = %w[trace debug info].freeze

        def call(event)
          io = STDOUT_LEVELS.include?(event.level.to_s) ? $stdout : $stderr
          message = event.message.to_s
          io.write(message.end_with?("\n") ? message : "#{message}\n")
          io.flush if io.respond_to?(:flush)
          nil
        end
      end

      # An IO-shaped writer that emits every written text as a log event
      # on a CLI channel.
      class ChannelWriter
        def initialize(channel = CHANNEL)
          @channel = channel
        end

        def puts(*lines)
          lines.flatten.each { |line| emit(line.to_s) }
          nil
        end

        def write(text)
          emit(text.to_s)
          text.to_s.bytesize
        end

        def print(*args)
          args.each { |arg| emit(arg.to_s) }
          nil
        end

        def flush
          nil
        end

        private

        def emit(text)
          Log.logger(@channel).info(text)
        end
      end

      class << self
        def precono_profile
          PROFILE
        end

        def precono_channels
          PROFILE["channels"]
        end

        # The declared channels: the CLI's own plus the metanorma core
        # providers', so one configuration surface covers compile and CLI
        # events.
        def channels
          cli_channels + metanorma_channels
        end

        def cli_channels
          PROFILE["channels"].map { |c| Precono::Channel.from_hash(c) }
        end

        def metanorma_channels
          Metanorma::Log.channels
        rescue StandardError
          []
        end

        def console_handler
          @console_handler ||= ConsoleHandler.new
        end

        # The CLI's default configuration: the CLI channels render to the
        # console, compile channels stay silent unless a sink is set.
        def base_configuration
          Metanorma::Log::Configuration.new(
            channels: channels,
            channel_sinks: { CONSOLE_PATTERN => [console_handler] },
          )
        end

        # The configuration of this Ractor.
        def configuration
          Metanorma::Context.current.log_configuration || base_configuration
        end

        # Install the CLI's console configuration for this invocation.
        def install!
          context = Metanorma::Context.current
          config = base_configuration
          context.log_configuration = config
          context.reset!(:metanorma_log_loggers)
          config
        end

        # Reconfigure the shared Metanorma::Log configuration, keeping the
        # declared channels and per-channel sinks.
        def configure
          builder = Metanorma::Log::ConfigurationBuilder.new(configuration)
          yield builder if block_given?
          config = builder.build
          context = Metanorma::Context.current
          context.log_configuration = config
          context.reset!(:metanorma_log_loggers)
          config
        end

        def reset!
          context = Metanorma::Context.current
          context.log_configuration = nil
          context.reset!(:metanorma_log_loggers)
          nil
        end

        def channel(name = CHANNEL)
          channels.find { |channel| channel.name == name.to_s }
        end

        def logger(name = CHANNEL)
          channel_object = channel(name) or
            raise ArgumentError, "unknown Precono channel: #{name}"
          Metanorma::Log::ChannelLogger.new(channel_object, configuration)
        end

        def emit(level, message, channel: CHANNEL, **attributes)
          logger(channel).add(level, message.to_s, **attributes)
        end

        def trace(message, **attributes)
          emit("trace", message, **attributes)
        end

        def debug(message, **attributes)
          emit("debug", message, **attributes)
        end

        def info(message, **attributes)
          emit("info", message, **attributes)
        end

        def warn(message, **attributes)
          emit("warn", message, **attributes)
        end

        def error(message, **attributes)
          emit("error", message, **attributes)
        end

        def fatal(message, **attributes)
          emit("fatal", message, **attributes)
        end

        # A log event on the progress channel.
        def progress(message, **attributes)
          emit("info", message, channel: PROGRESS_CHANNEL, **attributes)
        end

        # An IO-shaped writer to the CLI message channel.
        def output
          ChannelWriter.new(CHANNEL)
        end

        # An IO-shaped writer to the CLI progress channel.
        def progress_io
          ChannelWriter.new(PROGRESS_CHANNEL)
        end

        # Map a CLI error to its Precono::Diagnostic record (CLI_* code).
        def diagnostic_for(error, message: nil)
          code = ERROR_CODES.find { |klass, _| error.is_a?(klass) }&.last ||
            "CLI_ERROR"
          Precono::Diagnostic.new(
            code: code,
            severity: "error",
            message: (message || error.message).to_s,
            source: SOURCE,
          )
        end
      end
    end
  end
end
