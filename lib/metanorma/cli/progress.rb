# frozen_string_literal: true

module Metanorma
  module Cli
    # Progress monitor facade for compile runs.
    #
    # Modes: :tty (live block), :plain (one line per completion, plus
    # log records), :json (NDJSON events), :none. Selected by
    # METANORMA_PROGRESS, else :tty on a TTY and :plain otherwise.
    #
    # The renderers share one event protocol:
    #   [:started, file, worker_name]
    #   [:stage, file, stage_name, phase, secs, ok]
    #   [:done, file, errors]
    #   [:pdf_start, label] / [:pdf_done, label, secs, ok]
    #
    # The plain renderer emits its lines as Precono::LogEvents on the CLI
    # progress channel when no io is given (the CLI path); the interactive
    # tty and json renderers write to their stream (the terminal, or the
    # caller's io in specs).
    module Progress
      MODES = %w[tty plain json none].freeze

      autoload :Glyphs, "metanorma/cli/progress/glyphs"
      autoload :Palette, "metanorma/cli/progress/palette"
      autoload :State, "metanorma/cli/progress/state"
      autoload :Layout, "metanorma/cli/progress/layout"
      autoload :Terminal, "metanorma/cli/progress/terminal"
      autoload :NullRenderer, "metanorma/cli/progress/null_renderer"
      autoload :TtyRenderer, "metanorma/cli/progress/tty_renderer"
      autoload :PlainRenderer, "metanorma/cli/progress/plain_renderer"
      autoload :JsonRenderer, "metanorma/cli/progress/json_renderer"

      class << self
        def mode(explicit: nil, io: nil, env: ENV)
          value = (explicit || env["METANORMA_PROGRESS"]).to_s.strip.downcase
          return value.to_sym if MODES.include?(value)

          tty?(io, env) ? :tty : :plain
        end

        def tty?(io, env)
          stream = io || $stdout
          stream.respond_to?(:tty?) && stream.tty? &&
            env["TERM"] != "dumb" && !env.key?("CI")
        end

        def build(mode: nil, io: nil, env: ENV)
          renderer_for(self.mode(explicit: mode, io: io, env: env),
                       io: io, env: env)
        end

        def renderer_for(mode, io:, env:)
          case mode
          when :tty then tty_renderer(io || $stdout, env)
          when :plain
            PlainRenderer.new(io: io, glyphs: Glyphs.for(env: env))
          when :json then JsonRenderer.new(io: io || $stdout)
          else NullRenderer.new
          end
        end

        def tty_renderer(io, env)
          palette = Palette.new(depth: Palette.depth(io: io, env: env))
          TtyRenderer.new(io: io, glyphs: Glyphs.for(env: env),
                          palette: palette)
        end
      end
    end
  end
end
