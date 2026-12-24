# frozen_string_literal: true

module Metanorma
  module Cli
    module Progress
      # ANSI live-region writer: hides the cursor, redraws a block of lines
      # in place, and restores the terminal on finish or exit.
      class Terminal
        HIDE_CURSOR = "\e[?25l"
        SHOW_CURSOR = "\e[?25h"

        def initialize(io:)
          @io = io
          @lines = 0
          @started = false
        end

        def start
          return if @started

          @started = true
          write(HIDE_CURSOR)
          at_exit { restore }
        end

        def draw(lines)
          buf = +""
          buf << "\e[#{@lines}A" if @lines.positive?
          buf << "\r"
          lines.each { |line| buf << "\e[2K" << line << "\n" }
          buf << "\e[J" if lines.size < @lines
          write(buf)
          @lines = lines.size
        end

        # Clear the live block and restore the cursor.
        def finish
          return unless @started

          buf = +""
          if @lines.positive?
            buf << "\e[#{@lines}A\r\e[J"
          end
          buf << SHOW_CURSOR
          write(buf)
          @lines = 0
          @started = false
        end

        private

        def restore
          return unless @started

          buf = +""
          buf << "\e[#{@lines}A\r\e[J" if @lines.positive?
          buf << SHOW_CURSOR
          write(buf)
          @lines = 0
          @started = false
        end

        def write(str)
          @io.write(str)
          @io.flush if @io.respond_to?(:flush)
        rescue IOError, Errno::EPIPE
          nil
        end
      end
    end
  end
end
