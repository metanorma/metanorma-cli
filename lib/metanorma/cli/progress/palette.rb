# frozen_string_literal: true

module Metanorma
  module Cli
    module Progress
      # Synthwave neon citypop palette with truecolor / 256 / 16-colour /
      # no-colour degradation.
      class Palette
        RGB = {
          neon_pink: [255, 47, 214],
          hot_red: [255, 42, 109],
          electric_cyan: [5, 217, 232],
          neon_violet: [185, 103, 255],
          sunset_orange: [255, 139, 61],
          sunset_yellow: [255, 216, 102],
          neon_green: [57, 255, 20],
          dim: [107, 91, 149],
        }.freeze

        COLOR16 = {
          neon_pink: 35, hot_red: 91, electric_cyan: 36, neon_violet: 35,
          sunset_orange: 93, sunset_yellow: 93, neon_green: 92, dim: 2
        }.freeze

        COLOR256 = {
          neon_pink: 199, hot_red: 197, electric_cyan: 45, neon_violet: 135,
          sunset_orange: 208, sunset_yellow: 221, neon_green: 46, dim: 61
        }.freeze

        GRADIENT = %i[neon_violet neon_pink sunset_orange sunset_yellow].freeze
        RESET = "\e[0m"
        BOLD = "\e[1m"

        def self.depth(io:, env:)
          return :none if env.key?("NO_COLOR") && env["NO_COLOR"] != ""
          return :none unless io.respond_to?(:tty?) && io.tty?

          env_depth(env)
        end

        def self.env_depth(env)
          return :truecolor if env["COLORTERM"].to_s.match?(/truecolor|24bit/i)

          env["TERM"].to_s.include?("256") ? :ansi256 : :color16
        end

        def initialize(depth: :color16)
          @depth = depth
        end

        def color(token, text)
          text = text.to_s
          return text if @depth == :none || text.empty?

          code = ansi(token)
          code ? "#{code}#{text}#{RESET}" : text
        end

        # Interpolated colour along the synthwave gradient for a fraction
        # 0..1 (violet -> pink -> orange -> yellow).
        def gradient(frac, text)
          text = text.to_s
          return text if @depth == :none || text.empty?

          frac = frac.to_f.clamp(0.0, 1.0)
          if @depth == :truecolor
            r, g, b = gradient_rgb(frac)
            "\e[38;2;#{r};#{g};#{b}m#{text}#{RESET}"
          else
            token = GRADIENT[(frac * (GRADIENT.size - 1)).round]
            color(token, text)
          end
        end

        def bold(text)
          @depth == :none ? text.to_s : "#{BOLD}#{text}#{RESET}"
        end

        def dim(text)
          color(:dim, text)
        end

        private

        def ansi(token)
          case @depth
          when :truecolor then truecolor_ansi(RGB[token])
          when :ansi256 then ansi256(COLOR256[token])
          when :color16 then ansi16(COLOR16[token])
          end
        end

        def truecolor_ansi(rgb)
          rgb && "\e[38;2;#{rgb[0]};#{rgb[1]};#{rgb[2]}m"
        end

        def ansi256(index)
          index && "\e[38;5;#{index}m"
        end

        def ansi16(index)
          index && "\e[#{index}m"
        end

        def gradient_rgb(frac)
          stops = GRADIENT.map { |t| RGB.fetch(t) }
          pos = frac * (stops.size - 1)
          index = [pos.floor, stops.size - 2].min
          blend(stops[index], stops[index + 1], pos - index)
        end

        def blend(from, to, weight)
          [0, 1, 2].map { |k| (from[k] + ((to[k] - from[k]) * weight)).round }
        end
      end
    end
  end
end
