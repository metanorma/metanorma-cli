# frozen_string_literal: true

require "json"
require_relative "../log"

module Metanorma
  module Cli
    module Progress
      # NDJSON renderer for editor / CI integration.
      class JsonRenderer
        def initialize(io: Log.progress_io)
          @io = io
          @mutex = Mutex.new
        end

        def start(total:, workers:, files:)
          emit("start", total: total, workers: workers, files: files)
        end

        def record(event)
          @mutex.synchronize do
            emit(event.first.to_s, args: event[1..])
          end
        end

        def tick; end

        def log(file, severity, message)
          @mutex.synchronize do
            emit("log", file: file, severity: severity.to_s,
                        message: message.to_s)
          end
        end

        def live?
          false
        end

        def finish(summary)
          @mutex.synchronize do
            emit("summary", results: summary[:results],
                            elapsed: summary[:elapsed],
                            workers: summary[:workers],
                            artifacts: summary[:artifacts])
          end
        end

        private

        def emit(name, payload)
          @io.puts(JSON.generate({ event: name }.merge(payload)))
          @io.flush if @io.respond_to?(:flush)
        end
      end
    end
  end
end
