# frozen_string_literal: true

module Metanorma
  module Cli
    module Progress
      # No-op renderer (:none mode, or pool used without progress).
      class NullRenderer
        def start(total:, workers:, files:); end

        def record(_event); end

        def tick; end

        def log(_file, _severity, _message); end

        def live?
          false
        end

        def finish(_summary); end
      end
    end
  end
end
