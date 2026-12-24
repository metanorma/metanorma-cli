# frozen_string_literal: true

module Metanorma
  module Cli
    module Progress
      # Pure aggregate of progress events: per-document stages, worker
      # slots, PDF lane, overall percentage and ETA. No IO, no threads.
      class State
        STAGE_WEIGHTS = {
          "semantic" => 30, "relaton/extract" => 2, "font install" => 3,
          "presentation" => 35, "html" => 8, "doc" => 8, "pdf" => 14
        }.freeze
        DEFAULT_WEIGHT = 10
        DEFAULT_STAGE_SECS = 5.0
        DEFAULT_CLOCK = lambda do
          Process.clock_gettime(Process::CLOCK_MONOTONIC)
        end.freeze

        FileState = Struct.new(:file, :status, :worker, :stage, :stage_started,
                               :weight_done, :started, :finished, :errors,
                               keyword_init: true)
        WorkerSlot = Struct.new(:name, :label, :file, :stage, :pct, :elapsed,
                                :status, keyword_init: true)
        PdfLane = Struct.new(:current, :elapsed, :queue, keyword_init: true)
        Snapshot = Struct.new(:total, :done, :failed, :running, :queued,
                              :pct, :elapsed, :eta, :workers, :worker_count,
                              :pdf, :queued_files, keyword_init: true)

        attr_reader :total, :worker_count

        def initialize(total:, workers:, files:, clock: nil)
          @clock = clock || DEFAULT_CLOCK
          @started_at = @clock.call
          @total = total
          @worker_count = workers
          @files = build_files(files)
          @slot_order = []
          @slot_files = {}
          @stage_ewma = {}
          init_pdf_lane
        end

        def apply(event)
          case event.first
          when :started then on_started(event[1], event[2])
          when :stage then on_stage(event, completed: event[5])
          when :done then on_done(event[1], event[2])
          when :pdf_start then on_pdf_start(event[1])
          when :pdf_done then on_pdf_done
          end
          self
        end

        def snapshot(now = nil)
          now ||= @clock.call
          files = @files.values
          pct = percent(files, now)
          elapsed = now - @started_at
          Snapshot.new(
            total: @total, **file_counts(files), pct: pct, elapsed: elapsed,
            eta: eta_for(pct, elapsed), workers: worker_slots(now),
            worker_count: @worker_count, pdf: pdf_lane(now),
            queued_files: queued_files(files)
          )
        end

        private

        def build_files(files)
          Array(files).each_with_object({}) do |file, acc|
            name = file.to_s
            acc[name] = FileState.new(file: name, status: :queued,
                                      weight_done: 0.0)
          end
        end

        def init_pdf_lane
          @pdf_submitted = 0
          @pdf_started = 0
          @pdf_current = nil
          @pdf_started_at = nil
        end

        def file_counts(files)
          %i[done failed running queued].to_h do |status|
            [status, files.count { |file| file.status == status }]
          end
        end

        def percent(files, now)
          return 0.0 unless @total.positive?

          files.sum { |file| file_fraction(file, now) } / @total * 100.0
        end

        def queued_files(files)
          files.select { |file| file.status == :queued }.map(&:file)
        end

        def on_started(file, worker_name)
          state = @files[file] or return
          state.worker = worker_name
          state.started ||= @clock.call
          state.status = :running unless %i[done failed].include?(state.status)
          register_slot(worker_name, file)
        end

        def register_slot(worker_name, file)
          @slot_order << worker_name unless @slot_order.include?(worker_name)
          @slot_files[worker_name] = file
        end

        def on_stage(event, completed:)
          state = @files[event[1]] or return
          name = event[2].to_s
          if event[3] == :start
            stage_start(state, name)
          else
            stage_done(state, name, event[4], completed)
          end
        end

        def stage_start(state, name)
          state.status = :running
          state.stage = name
          state.stage_started = @clock.call
          state.started ||= @clock.call
          @pdf_submitted += 1 if name == "pdf"
        end

        def stage_done(state, name, secs, completed)
          state.weight_done += weight_for(name)
          state.stage = nil if state.stage == name
          record_stage_secs(name, secs) if secs && completed
        end

        def on_done(file, errors)
          state = @files[file] or return
          errs = Array(errors)
          state.errors = errs
          state.status = errs.empty? ? :done : :failed
          state.finished = @clock.call
          state.stage = nil
        end

        def on_pdf_start(label)
          @pdf_current = label.to_s
          @pdf_started += 1
          @pdf_started_at = @clock.call
        end

        def on_pdf_done
          @pdf_current = nil
          @pdf_started_at = nil
        end

        def file_fraction(state, now)
          return 1.0 if %i[done failed].include?(state.status)
          return 0.0 if state.status == :queued

          frac = state.weight_done / 100.0
          if state.stage
            frac += in_stage_fraction(state, now) * weight_for(state.stage) /
              100.0
          end
          frac.clamp(0.0, 1.0)
        end

        def in_stage_fraction(state, now)
          expected = @stage_ewma[state.stage] || DEFAULT_STAGE_SECS
          elapsed = now - (state.stage_started || now)
          (elapsed / expected).clamp(0.0, 0.9)
        end

        def weight_for(name)
          STAGE_WEIGHTS.fetch(name.to_s) { DEFAULT_WEIGHT }
        end

        def record_stage_secs(name, secs)
          prev = @stage_ewma[name]
          @stage_ewma[name] = prev ? (prev * 0.6) + (secs * 0.4) : secs
        end

        def eta_for(pct, elapsed)
          return nil if pct < 1.0 || elapsed <= 0

          remaining = elapsed * ((100.0 / pct) - 1.0)
          remaining.positive? ? remaining : nil
        end

        def worker_slots(now)
          names = @slot_order.first(@worker_count)
          slots = names.map { |name| worker_slot(name, now) }
          (slots.size...@worker_count).each do |index|
            slots << WorkerSlot.new(label: "w#{index + 1}", status: :idle)
          end
          slots
        end

        def worker_slot(name, now)
          state = @files[@slot_files[name]]
          return idle_slot(name) unless state

          WorkerSlot.new(name: name, label: slot_label(name),
                         file: state.file, stage: state.stage,
                         pct: file_fraction(state, now) * 100.0,
                         elapsed: now - (state.started || now),
                         status: state.status)
        end

        def idle_slot(name)
          WorkerSlot.new(name: name, label: slot_label(name), status: :idle)
        end

        def slot_label(name)
          idx = name.to_s[/:(\d+)\z/, 1]
          idx ? "w#{idx.to_i + 1}" : name.to_s
        end

        def pdf_lane(now)
          return nil if @pdf_submitted.zero?

          PdfLane.new(current: @pdf_current,
                      elapsed: @pdf_started_at ? now - @pdf_started_at : nil,
                      queue: [@pdf_submitted - @pdf_started, 0].max)
        end
      end
    end
  end
end
