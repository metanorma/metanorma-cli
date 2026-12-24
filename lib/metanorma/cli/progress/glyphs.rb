# frozen_string_literal: true

module Metanorma
  module Cli
    module Progress
      # Glyph sets for the progress monitor. The default theme is
      # :synthwave (emoji + unicode blocks); a unicode glyph set and an
      # ASCII set are the fallbacks for terminals without emoji.
      class Glyphs
        SYNTHWAVE = {
          banner: "🌆",
          doc: "📜",
          worker: "🕹️",
          running: "🏎️",
          queued: "📼",
          waiting: "⏳",
          idle: "💤",
          elapsed: "⏱️",
          eta: "🧭",
          busy: "🕹️",
          success: "✅",
          failed: "💥",
          slowest: "🐢",
          output: "📦",
          finished: "🎆",
          pdf: "☕ 🖨️",
          arrow: "→",
          bar_fill: "▓",
          bar_tip: "🌅",
          bar_empty: "░",
          bar_done: "🎆",
          stage_default: "⚙️",
          stages: {
            "semantic" => "🧬",
            "presentation" => "🎨",
            "html" => "🌐",
            "doc" => "📝",
            "pdf" => "🖨️",
            "font install" => "🔤",
            "relaton/extract" => "🔗",
          }.freeze,
          spinner: %w[🌑 🌒 🌓 🌔 🌕 🌖 🌗 🌘].freeze,
        }.freeze

        UNICODE = {
          banner: "",
          doc: "",
          worker: "",
          running: "",
          queued: "",
          waiting: "",
          idle: "",
          elapsed: "",
          eta: "",
          busy: "",
          success: "✓",
          failed: "✗",
          slowest: "",
          output: "",
          finished: "",
          pdf: "",
          arrow: "→",
          bar_fill: "█",
          bar_tip: "█",
          bar_empty: "░",
          bar_done: "█",
          stage_default: "·",
          stages: {}.freeze,
          spinner: %w[⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏].freeze,
        }.freeze

        ASCII = {
          banner: "",
          doc: "",
          worker: "",
          running: "",
          queued: "",
          waiting: "",
          idle: "",
          elapsed: "",
          eta: "",
          busy: "",
          success: "OK",
          failed: "ERR",
          slowest: "",
          output: "",
          finished: "",
          pdf: "",
          arrow: "->",
          bar_fill: "#",
          bar_tip: "#",
          bar_empty: "-",
          bar_done: "#",
          stage_default: "*",
          stages: {}.freeze,
          spinner: %w[| / - \\].freeze,
        }.freeze

        attr_reader :theme

        def self.for(env: ENV, emoji: true)
          return new(ASCII) if !emoji || env["METANORMA_ASCII"] == "1"
          return new(SYNTHWAVE) if utf8?(env)

          new(UNICODE)
        end

        def self.utf8?(env)
          locale = locale_for(env)
          return Encoding.default_external == Encoding::UTF_8 if locale.empty?

          locale.match?(/utf-?8/i)
        end

        def self.locale_for(env)
          locale = env["LC_ALL"]
          locale = env["LC_CTYPE"] if locale.to_s.empty?
          locale.to_s.empty? ? env["LANG"].to_s : locale.to_s
        end

        def initialize(theme)
          @theme = theme
        end

        def [](key)
          theme[key]
        end

        def stage(name)
          theme[:stages][name.to_s] || theme[:stage_default]
        end

        ZERO_WIDTH = [0xFE0F, 0x200D].freeze
        WIDE_RANGES = [
          0x1F000..0x1FAFF, 0x2600..0x27BF,
          0x2300..0x23FF, 0x2B00..0x2BFF
        ].freeze

        # Cell width of a string, approximating emoji as double width.
        def self.cells(str)
          str.to_s.each_char.sum { |char| cell_width(char.ord) }
        end

        def self.cell_width(codepoint)
          return 0 if ZERO_WIDTH.include?(codepoint)

          wide?(codepoint) ? 2 : 1
        end

        def self.wide?(codepoint)
          WIDE_RANGES.any? { |range| range.cover?(codepoint) }
        end
      end
    end
  end
end
