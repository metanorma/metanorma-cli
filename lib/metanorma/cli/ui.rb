# frozen_string_literal: true

require "thor"

module Metanorma
  module Cli
    # User-facing CLI messages. Every method emits a Precono::LogEvent on
    # the CLI's metanorma_cli.output channel (see Metanorma::Cli::Log); the
    # configured sinks (the console handler by default, --log-jsonl) decide
    # where it goes.
    class UI < Thor
      class << self
        def ask(message, options = {})
          new.ask(message, options)
        end

        def say(message)
          Log.info(message.to_s)
        end

        def info(message)
          say(["[info]", message].join(": "))
        end

        def warn(message)
          Log.warn(message.to_s)
        end

        def debug(message, enabled: false)
          say(["[debug]", message].join(": ")) if enabled
        end

        def error(message)
          Log.error(message.to_s)
        end

        def table(header, data)
          table_rows(header, data).each { |line| Log.info(line) }
        end

        def run(command)
          require "open3"
          Open3.capture3(command)
        end

        private

        # Aligned text rows for a Thor-style table.
        def table_rows(header, data)
          rows = [header, *data].map { |row| Array(row).map(&:to_s) }
          widths = column_widths(rows)
          rows.map { |row| format_row(row, widths) }
        end

        def column_widths(rows)
          rows.transpose.map { |col| col.map(&:length).max }
        end

        def format_row(row, widths)
          row.each_with_index.map { |cell, index| cell.ljust(widths[index]) }
            .join("  ").rstrip
        end
      end
    end
  end
end
