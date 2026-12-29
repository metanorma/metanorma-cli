# frozen_string_literal: true

module Metanorma
  module Cli
    # The single user-facing output boundary for the CLI: everything the
    # CLI prints goes through these streams. They default to $stdout and
    # $stderr; callers (and specs) can inject their own streams.
    module Output
      class << self
        attr_writer :out, :err

        def out
          @out || $stdout
        end

        def err
          @err || $stderr
        end

        def reset!
          @out = nil
          @err = nil
        end
      end
    end
  end
end
