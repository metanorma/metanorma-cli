# frozen_string_literal: true

require "precono"
require "metanorma/log"

module Metanorma
  module Cli
    # The CLI's Precono provider and output boundary.
    #
    # Every user-facing CLI message is a Precono::LogEvent on a declared
    # CLI channel (metanorma_cli.output, metanorma_cli.progress), emitted
    # through the shared Metanorma::Log channel configuration. The CLI's
    # default sink renders the events for humans ({ConsoleHandler});
    # --log-jsonl adds a JSONL sink alongside it, so CLI and compile events
    # share one channel tree and one sink configuration
    # (metanorma/metanorma#2078).
    module Log
      SOURCE = "metanorma_cli"
      CHANNEL = "metanorma_cli.output"
      PROGRESS_CHANNEL = "metanorma_cli.progress"
      # The channel pattern the console sink is attached to.
      CHANNEL_PATTERN = "metanorma_cli.*"

      # The CLI's Precono profile fragment: provider API, mirroring
      # Metanorma::Log::PROFILE.
      PROFILE = Precono::DeepFreeze.call(
        {
          "profile" => SOURCE,
          "profile_version" => "0.1.0",
          "schema_version" => Precono::SCHEMA_VERSION,
          "source" => SOURCE,
          "description" =>
            "Metanorma CLI commands, compile progress and output.",
          "code_prefixes" => ["CLI_"],
          "channels" => [
            {
              "name" => CHANNEL,
              "level" => "info",
              "source" => SOURCE,
              "description" => "CLI command messages, prompts and results.",
            },
            {
              "name" => PROGRESS_CHANNEL,
              "level" => "info",
              "source" => SOURCE,
              "description" =>
                "Compile run progress, completion lines and summaries.",
            },
          ],
        },
      )

      class << self
        def precono_profile
          PROFILE
        end

        def precono_channels
          PROFILE["channels"]
        end

        # The CLI's declared channels as Precono::Channel value objects.
        def channels
          @channels ||= PROFILE["channels"].map do |channel|
            Precono::Channel.from_hash(channel)
          end.freeze
        end

        def channel(name)
          name = name.to_s
          channels.find { |candidate| candidate.name == name } or
            raise ArgumentError, "unknown CLI Precono channel: #{name}"
        end

        # A ChannelLogger for one of the CLI's channels over the shared
        # per-Ractor Metanorma::Log configuration (same levels and sinks as
        # the metanorma.* channels).
        def logger(name = CHANNEL)
          ensure_console!
          Metanorma::Log::ChannelLogger.new(channel(name),
                                            Metanorma::Log.configuration)
        end

        def say(message, level: :info, channel: CHANNEL, attributes: nil)
          logger(channel).add(level, message, attributes: attributes)
        end

        def info(message, **)
          say(message, level: :info, **)
        end

        def warn(message, **)
          say(message, level: :warn, **)
        end

        def error(message, **)
          say(message, level: :error, **)
        end

        # Emit a whole report or text block: to +io+ when one is supplied
        # (programmatic callers), else as one info event on the CLI channel
        # so the console and --log-jsonl sinks both receive it.
        def emit(text, io = nil)
          if io
            io.puts(text)
          else
            logger.info(text.to_s.chomp)
          end
        end

        # Attach the human console sink to the CLI channels when no sink
        # covers them yet. The CLI is the host: its own channels always
        # have somewhere to go, while other libraries' channels stay
        # silent unless the host configures them (or --log-jsonl does).
        def ensure_console!
          config = Metanorma::Log.configuration
          return if console_configured?(config)

          Metanorma::Log.configure do |builder|
            builder.channel(CHANNEL_PATTERN).sink = ConsoleHandler.new
          end
        end

        def console_configured?(config)
          config.channel_sinks.key?(CHANNEL_PATTERN) || !config.sinks.empty?
        end
      end

      # The CLI's default Precono sink: prints each event's message to the
      # human console. Info and below go to stdout, warn and above to
      # stderr. The streams resolve the current $stdout/$stderr on every
      # event, so a redirected stream (a capture, a spec) is honoured.
      class ConsoleHandler
        ERROR_LEVELS = %w[warn error fatal].freeze

        def call(event)
          io = error_level?(event.level) ? $stderr : $stdout
          io.write("#{event.message}\n") unless event.message.nil?
          io.flush if io.respond_to?(:flush)
          nil
        end

        private

        def error_level?(level)
          ERROR_LEVELS.include?(level.to_s)
        end
      end
    end
  end
end
