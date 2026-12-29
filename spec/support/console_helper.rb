# frozen_string_literal: true

require "stringio"

module Metanorma
  module ConsoleHelper
    # Swap $stdout and $stderr for fresh StringIOs for the duration of the
    # block and return [stdout, stderr].
    def capture_io
      original_out = $stdout
      original_err = $stderr
      out = StringIO.new
      err = StringIO.new
      $stdout = out
      $stderr = err
      begin
        yield
      ensure
        $stdout = original_out
        $stderr = original_err
      end
      [out.string, err.string]
    end

    def capture_stdout
      original_stdout = $stdout
      $stdout = fake = StringIO.new

      begin
        yield
      ensure
        $stdout = original_stdout
      end

      fake.string
    end

    def capture_stderr
      original_stderr = $stderr
      $stderr = fake = StringIO.new

      begin
        yield
      ensure
        $stderr = original_stderr
      end

      fake.string
    end

    # Run the CLI in-process with both output streams captured. Returns
    # [stdout, stderr, status]; +status+ is the SystemExit status, or 0
    # when the command returned normally.
    def run_cli(*args)
      status = 0
      stdout, stderr = capture_io do
        Metanorma::Cli.start(args.flatten.map(&:to_s))
      rescue SystemExit => e
        status = e.status
      end
      [stdout, stderr, status]
    end
  end
end
