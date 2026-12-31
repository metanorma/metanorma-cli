# frozen_string_literal: true

require "thor"
require_relative "log"

module Metanorma
  module Cli
    # User-facing CLI messages. Every message is emitted as a Precono
    # LogEvent on the CLI's metanorma.cli channel (see Cli::Log); the
    # configured sinks render it (console handler by default, --log-jsonl
    # when requested).
    class UI
      class << self
        def ask(message, options = {})
          Log.info(message.to_s)
          default = options[:default]
          answer = $stdin.gets
          return default.to_s if answer.nil?

          answer.chomp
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
          return unless enabled

          Log.debug(["[debug]", message].join(": "))
        end

        def error(message)
          Log.error(message.to_s)
        end

        def table(header, data)
          table_lines(header, data).each { |line| Log.info(line) }
        end

        def run(command)
          require "open3"
          Open3.capture3(command)
        end

        private

        # Aligned text rows (the Thor table layout, without a shell).
        def table_lines(header, data)
          rows = [header, *data].map { |row| Array(row).map(&:to_s) }
          widths = rows.transpose.map { |column| column.map(&:length).max }
          rows.map { |row| format_table_row(row, widths) }
        end

        def format_table_row(row, widths)
          row.each_with_index.map do |cell, index|
            cell.ljust(widths[index])
          end.join("  ").rstrip
        end
      end
    end
  end
end
