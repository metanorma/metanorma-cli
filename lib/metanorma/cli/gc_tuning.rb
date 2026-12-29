# frozen_string_literal: true

require "rbconfig"

module Metanorma
  module Cli
    # Boot-time tuning of CRuby's GC malloc limits.
    #
    # CRuby reads RUBY_GC_MALLOC_LIMIT (and the related limits) at boot
    # only: GC.config exposes no runtime knob for them (on Ruby 4.1 it
    # accepts only :rgengc_allow_full_mark and :implementation). Its 16 MiB
    # defaults make a large document compile spend most of its wall clock
    # re-marking a multi-GB heap, so when the caller has not set limits of
    # its own the CLI re-executes itself once with raised ones.
    #
    # Explicit RUBY_GC_* variables always win, and METANORMA_NO_GC_TUNING
    # opts out entirely. The defaults are the ones the sinocrypt corpus CI
    # measured (see metanorma/metanorma#2045).
    module GcTuning
      LIMITS = {
        "RUBY_GC_MALLOC_LIMIT" => "134217728",
        "RUBY_GC_MALLOC_LIMIT_MAX" => "536870912",
        "RUBY_GC_OLDMALLOC_LIMIT" => "134217728",
        "RUBY_GC_OLDMALLOC_LIMIT_MAX" => "536870912",
      }.freeze

      OPT_OUT_ENV = "METANORMA_NO_GC_TUNING"
      TUNED_ENV = "METANORMA_GC_TUNED"

      module_function

      # The environment additions for the tuned child process, or nil when
      # no re-execution is needed: the caller opted out, the process was
      # already re-executed, or every limit is already set.
      #
      # Each limit is filled in only when its variable is absent, so an
      # explicit RUBY_GC_* value from the caller is never overridden.
      def reexec_env(env = ENV)
        return if disabled?(env) || env.key?(TUNED_ENV)

        additions = LIMITS.reject { |name, _| env.key?(name) }
        return if additions.empty?

        additions.merge(TUNED_ENV => "1")
      end

      def disabled?(env)
        value = env[OPT_OUT_ENV]
        !value.nil? && !value.empty?
      end

      # Re-execute +script+ with the GC malloc limits raised. Returns false
      # (without executing) when there is nothing to do.
      def apply!(argv = ARGV, script = $PROGRAM_NAME, env: ENV)
        additions = reexec_env(env)
        return false unless additions

        Kernel.exec(additions, RbConfig.ruby, script, *argv)
      end
    end
  end
end
