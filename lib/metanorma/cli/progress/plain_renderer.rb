# frozen_string_literal: true

module Metanorma
  module Cli
    module Progress
      # Non-TTY renderer: one line per completed document plus a summary.
      #
      # Each line is emitted as a Precono::LogEvent on the CLI's progress
      # channel (Metanorma::Cli::Log), so the console and --log-jsonl sinks
      # both receive it. An explicit +io+ bypasses the channel and writes
      # straight to that stream (for embedders and the progress specs).
      class PlainRenderer
        def initialize(glyphs:, io: nil)
          @io = io
          @glyphs = glyphs
          @mutex = Mutex.new
          @state = nil
          @started = {}
          @count = 0
        end

        def start(total:, workers:, files:)
          @state = State.new(total: total, workers: workers, files: files)
        end

        def record(event)
          @mutex.synchronize do
            @state.apply(event)
            case event.first
            when :started then @started[event[1]] = now
            when :done then report_done(event[1], event[2])
            end
          end
        end

        def tick; end

        def log(file, severity, message)
          @mutex.synchronize do
            emit("[#{severity.to_s.downcase}] #{File.basename(file)}: " \
                 "#{message}")
          end
        end

        def live?
          false
        end

        def finish(summary)
          layout = Layout.new(glyphs: @glyphs,
                              palette: Palette.new(depth: :none))
          layout.summary_lines(summary).each { |line| emit(line) }
        end

        private

        def report_done(file, errors)
          errors = Array(errors)
          @count += 1
          emit(done_line(file, errors, @state.snapshot))
        end

        def emit(line)
          if @io
            @io.puts(line)
            flush
          else
            Log.logger(Log::PROGRESS_CHANNEL).info(line)
          end
        end

        def done_line(file, errors, snap)
          secs = now - (@started[file] || now)
          "[#{@count}/#{snap.total} " \
            "#{format('%<pct>3d', pct: snap.pct.to_i)}%] " \
            "#{mark(errors)} #{File.basename(file)} " \
            "(#{format('%.1f', secs)}s)#{error_suffix(errors)}"
        end

        def mark(errors)
          errors.empty? ? @glyphs[:success] : @glyphs[:failed]
        end

        def error_suffix(errors)
          return "" if errors.empty?

          " — #{errors.size} #{errors.size == 1 ? 'error' : 'errors'}"
        end

        def flush
          @io.flush if @io.respond_to?(:flush)
        end

        def now
          Process.clock_gettime(Process::CLOCK_MONOTONIC)
        end
      end
    end
  end
end
