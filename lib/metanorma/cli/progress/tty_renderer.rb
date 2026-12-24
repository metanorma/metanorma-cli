# frozen_string_literal: true

module Metanorma
  module Cli
    module Progress
      # Live TTY renderer: in-place redraw of the Layout block at ~10 Hz.
      class TtyRenderer
        def initialize(glyphs:, palette:, io: $stdout)
          @io = io
          @glyphs = glyphs
          @palette = palette
          @mutex = Mutex.new
          @state = nil
          @spin = 0
        end

        def start(total:, workers:, files:)
          @state = State.new(total: total, workers: workers, files: files)
          @terminal = Terminal.new(io: @io)
          @terminal.start
          render
        end

        def record(event)
          @mutex.synchronize { @state.apply(event) }
        end

        def tick
          @spin += 1
          render
        end

        # Log lines go to the document's log file; the live block stays
        # clean and the failure summary points at that file.
        def log(_file, _severity, _message); end

        def live?
          true
        end

        def finish(summary)
          @mutex.synchronize do
            @terminal.finish
            layout.summary_lines(summary).each { |line| @io.puts(line) }
            flush
            @state = nil
          end
        end

        private

        def render
          @mutex.synchronize do
            next unless @state

            @terminal.draw(layout.render(@state.snapshot, spin: @spin))
          end
        end

        def layout
          Layout.new(glyphs: @glyphs, palette: @palette, width: width)
        end

        def width
          cols = terminal_width
          cols.nil? || cols < 20 ? env_width : cols
        rescue StandardError
          env_width
        end

        def terminal_width
          return nil unless @io.respond_to?(:winsize)

          size = @io.winsize
          size && size[1]
        end

        def env_width
          ENV.fetch("COLUMNS", "100").to_i
        end

        def flush
          @io.flush if @io.respond_to?(:flush)
        end
      end
    end
  end
end
