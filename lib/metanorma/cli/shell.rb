# frozen_string_literal: true

require "thor"
require "metanorma/cli/output"

module Metanorma
  module Cli
    # Thor shell wired to {Metanorma::Cli::Output}: every UI message —
    # say, error, table — honours the injected output streams.
    class Shell < Thor::Shell::Color
      protected

      def stdout
        Output.out
      end

      def stderr
        Output.err
      end
    end
  end
end

# Every Thor command in the CLI (Command, UI, nested commands) defaults
# to this shell, so Thor's own help/error output honours the boundary.
Thor::Base.shell = Metanorma::Cli::Shell
