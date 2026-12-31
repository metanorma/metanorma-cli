# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"
require "metanorma/cli/gc_tuning"
require "open3"
require "rbconfig"
require "tmpdir"

RSpec.describe Metanorma::Cli::GcTuning do
  describe ".reexec_env" do
    it "raises the malloc limits when the caller set none" do
      expect(described_class.reexec_env({})).to eq(
        "RUBY_GC_MALLOC_LIMIT" => "134217728",
        "RUBY_GC_MALLOC_LIMIT_MAX" => "536870912",
        "RUBY_GC_OLDMALLOC_LIMIT" => "134217728",
        "RUBY_GC_OLDMALLOC_LIMIT_MAX" => "536870912",
        "METANORMA_GC_TUNED" => "1",
      )
    end

    it "keeps an explicit limit and fills in the remaining ones" do
      env = described_class
        .reexec_env("RUBY_GC_MALLOC_LIMIT" => "268435456")
      expect(env).to eq(
        "RUBY_GC_MALLOC_LIMIT_MAX" => "536870912",
        "RUBY_GC_OLDMALLOC_LIMIT" => "134217728",
        "RUBY_GC_OLDMALLOC_LIMIT_MAX" => "536870912",
        "METANORMA_GC_TUNED" => "1",
      )
    end

    it "does nothing when every limit is already set" do
      expect(described_class.reexec_env(described_class::LIMITS)).to be_nil
    end

    it "does nothing when the caller opted out" do
      env = { "METANORMA_NO_GC_TUNING" => "1" }
      expect(described_class.reexec_env(env)).to be_nil
    end

    it "treats an empty opt-out value as unset" do
      env = { "METANORMA_NO_GC_TUNING" => "" }
      expect(described_class.reexec_env(env)).not_to be_nil
    end

    it "does nothing after the re-exec" do
      env = described_class::LIMITS.merge("METANORMA_GC_TUNED" => "1")
      expect(described_class.reexec_env(env)).to be_nil
    end
  end

  describe ".apply!" do
    def capture_probe(body, env = {})
      Dir.mktmpdir("gc-tuning-") do |dir|
        script = File.join(dir, "probe.rb")
        File.write(script, body)
        out, err, status = Open3.capture3(untuned_env.merge(env),
                                          RbConfig.ruby, script)
        expect(status.success?).to be(true), err
        out.split
      end
    end

    def probe(env = {})
      capture_probe(<<~RUBY, env)
        require "metanorma/cli/gc_tuning"

        Metanorma::Cli::GcTuning.apply!(ARGV, __FILE__)

        puts [GC.stat[:malloc_increase_bytes_limit],
              GC.stat[:oldmalloc_increase_bytes_limit],
              ENV.fetch("RUBY_GC_MALLOC_LIMIT", "unset"),
              ENV.fetch("METANORMA_GC_TUNED", "unset")].join(" ")
      RUBY
    end

    def untuned_env
      {
        "RUBYLIB" => File.expand_path("../../../lib", __dir__),
        "RUBY_GC_MALLOC_LIMIT" => nil,
        "RUBY_GC_MALLOC_LIMIT_MAX" => nil,
        "RUBY_GC_OLDMALLOC_LIMIT" => nil,
        "RUBY_GC_OLDMALLOC_LIMIT_MAX" => nil,
        "METANORMA_GC_TUNED" => nil,
        "METANORMA_NO_GC_TUNING" => nil,
      }
    end

    # The defaults are platform/runtime dependent (Ruby 4.0 on Windows
    # starts with different malloc limits than 16 MiB), so capture the
    # child's own pre-apply limits instead of asserting fixed constants.
    def opt_out_probe
      body = <<~RUBY
        require "metanorma/cli/gc_tuning"

        before = [GC.stat[:malloc_increase_bytes_limit],
                  GC.stat[:oldmalloc_increase_bytes_limit]]
        Metanorma::Cli::GcTuning.apply!(ARGV, __FILE__)
        after = [GC.stat[:malloc_increase_bytes_limit],
                 GC.stat[:oldmalloc_increase_bytes_limit]]

        puts (before + after + [ENV.fetch("RUBY_GC_MALLOC_LIMIT", "unset"),
                                ENV.fetch("METANORMA_GC_TUNED", "unset")]).join(" ")
      RUBY
      values = capture_probe(body, "METANORMA_NO_GC_TUNING" => "1")
      { before: values[0, 2], after: values[2, 2], env: values[4, 2] }
    end

    it "re-executes with the raised limits Ruby applies at boot" do
      expect(probe).to eq(%w(134217728 134217728 134217728 1))
    end

    it "keeps an explicit limit the caller set" do
      expect(probe("RUBY_GC_MALLOC_LIMIT" => "268435456"))
        .to eq(%w(268435456 134217728 268435456 1))
    end

    it "leaves the runtime defaults when the caller opted out" do
      result = opt_out_probe
      expect(result[:before]).to all(match(/\A\d+\z/))
      expect(result[:after]).to eq(result[:before])
      expect(result[:env]).to eq(%w(unset unset))
    end
  end
end
# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
