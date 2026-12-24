# frozen_string_literal: true

module Metanorma
  module Cli
    module Progress
      # Renders a {State} snapshot into terminal lines (no IO, no ANSI
      # escapes beyond those returned by Palette).
      class Layout
        OVERALL_BAR = 32
        WORKER_BAR = 14

        def initialize(glyphs:, palette:, width: 100)
          @g = glyphs
          @p = palette
          @width = width
        end

        def render(snap, spin: 0)
          lines = [header(snap), overall_bar(snap), metrics(snap), ""]
          lines.concat(snap.workers.map { |w| worker_row(w, spin) })
          lines << ""
          lines.concat(lane_rows(snap, spin))
          lines
        end

        # Static summary printed after the live block is cleared.
        def summary_lines(summary)
          results = summary[:results] || []
          failed = results.reject { |r| Array(r[:errors]).empty? }
          return [summary_success(results, summary)] if failed.empty?

          lines = [summary_failure(results, failed, summary), ""]
          lines + failed.flat_map { |r| failure_lines(r, summary) }
        end

        private

        def summary_success(results, summary)
          " #{@g[:finished]} #{results.size} documents compiled in " \
            "#{clock(summary[:elapsed])} · #{@g[:worker]} " \
            "#{summary[:workers]} workers"
        end

        def summary_failure(results, failed, summary)
          " #{@g[:failed]} #{results.size - failed.size} of " \
            "#{results.size} documents compiled in " \
            "#{clock(summary[:elapsed])} · #{failed.size} failed"
        end

        def failure_lines(result, summary)
          errors = Array(result[:errors])
          [" #{@g[:failed]} #{@g[:doc]} " \
           "#{File.basename(result[:file])} — #{error_count(errors)}"] +
            artifact_lines(summary, result[:file])
        end

        def error_count(errors)
          "#{errors.size} #{errors.size == 1 ? 'error' : 'errors'}"
        end

        def artifact_lines(summary, file)
          Array(summary[:artifacts] && summary[:artifacts][file])
            .map { |kind, path| "   #{@g[:arrow]} #{kind}: #{path}" }
        end

        def header(snap)
          " #{@g[:banner]} metanorma compile · #{@g[:doc]} #{snap.total} " \
            "documents · #{@g[:worker]} #{snap.worker_count} workers · " \
            "#{@g[:pdf]} pdf 1 (serial)"
        end

        def overall_bar(snap)
          " #{bar(snap.pct, OVERALL_BAR)}  " \
            "#{@p.bold(format('%<pct>d%%', pct: snap.pct))}   " \
            "#{snap.done}/#{snap.total}"
        end

        def metrics(snap)
          " #{metric_parts(snap).join(' · ')}"
        end

        def metric_parts(snap)
          timing_parts(snap) + status_parts(snap)
        end

        def timing_parts(snap)
          [
            "#{@g[:elapsed]} #{clock(snap.elapsed)}",
            "#{@g[:eta]} ETA #{snap.eta ? clock(snap.eta) : '—'}",
            "#{@g[:running]} #{snap.running} running",
            "#{@g[:queued]} #{snap.queued} queued",
          ]
        end

        def status_parts(snap)
          numeric_part(snap) + [busy_part(snap)]
        end

        def numeric_part(snap)
          [
            "#{@g[:success]} #{snap.done}",
            "#{@g[:failed]} #{snap.failed}",
          ]
        end

        def busy_part(snap)
          busy = snap.workers.count { |w| w.status == :running }
          "#{@g[:busy]} #{busy}/#{snap.worker_count} busy"
        end

        def worker_row(slot, spin)
          prefix = " #{@g[:worker]} #{slot.label}  " \
                   "#{status_glyph(slot.status, spin)}"
          return "#{prefix}  #{@g[:idle]} idle" if slot.file.nil?

          name = "#{@g[:doc]} #{truncate(File.basename(slot.file), 34)}"
          return "#{prefix}  #{name}" unless slot.status == :running

          running_row(prefix, name, slot)
        end

        def running_row(prefix, name, slot)
          stage_text = slot.stage ? "#{@g.stage(slot.stage)} #{slot.stage}" : ""
          "#{prefix}  #{name}  #{stage_text}  " \
            "#{format('%<pct>d%%', pct: slot.pct)}  " \
            "#{bar(slot.pct, WORKER_BAR)}  #{slot.elapsed.round(1)}s"
        end

        def status_glyph(status, spin)
          case status
          when :running then @g[:spinner][spin % @g[:spinner].size]
          when :done then @p.color(:neon_green, @g[:success])
          when :failed then @p.color(:hot_red, @g[:failed])
          else @p.dim(@g[:idle])
          end
        end

        def lane_rows(snap, spin)
          rows = []
          rows << pdf_row(snap, spin) if snap.pdf
          rows << queued_row(snap) if snap.queued.positive?
          rows
        end

        def pdf_row(snap, spin)
          pdf = snap.pdf
          parts = [" #{@g[:pdf]}  #{pdf_glyph(pdf, spin)}  " \
                   "#{pdf_current(pdf)}"]
          parts << "#{pdf.elapsed.round(1)}s" if pdf.elapsed
          parts << "#{@g[:queued]} #{pdf.queue} waiting" if pdf.queue.positive?
          parts.join("  ")
        end

        def pdf_glyph(pdf, spin)
          return @g[:waiting] unless pdf.current

          @g[:spinner][spin % @g[:spinner].size]
        end

        def pdf_current(pdf)
          return "idle" unless pdf.current

          "#{@g[:doc]} #{File.basename(pdf.current)}"
        end

        def queued_row(snap)
          names = snap.queued_files.first(3).map { |f| File.basename(f) }
          extra = snap.queued_files.size - names.size
          line = " #{@g[:queued]} queued  #{names.join(' · ')}"
          line += " · +#{extra} more" if extra.positive?
          line
        end

        # Synthwave sunset gradient bar: cells + a tip glyph (2 cells).
        def bar(pct, width)
          cells = [width - 2, 4].max
          filled = pct >= 100 ? cells : (pct / 100.0 * cells).round
          out = +""
          cells.times { |i| out << bar_cell(i, filled, cells) }
          out << (pct >= 100 ? @g[:bar_done] : @g[:bar_tip])
        end

        def bar_cell(index, filled, cells)
          if index < filled
            @p.gradient(index.to_f / cells, @g[:bar_fill])
          else
            @p.dim(@g[:bar_empty])
          end
        end

        def clock(secs)
          secs = secs.to_f
          format("%<min>02d:%<sec>02d", min: (secs / 60).to_i,
                                        sec: (secs % 60).to_i)
        end

        def truncate(str, width)
          str = str.to_s
          return str if Glyphs.cells(str) <= width

          out = +""
          str.each_char do |ch|
            break if Glyphs.cells("#{out}#{ch}…") > width

            out << ch
          end
          "#{out}…"
        end
      end
    end
  end
end
