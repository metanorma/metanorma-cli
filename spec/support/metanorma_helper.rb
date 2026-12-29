require "fileutils"
require "tmpdir"
require "open3"
require "rbconfig"

module Metanorma
  module Helper
    def stub_system_home_directory
      allow(Dir).to receive(:home)
        .and_return(Dir.tmpdir)
    end

    # Run the CLI as a subprocess with every stream captured. Returns
    # [stdout, stderr, status].
    def run_metanorma(*args, chdir: nil, env: {})
      exe = Metanorma::Cli.root_path.join("exe", "metanorma").to_s
      child_env = env.dup
      child_env["PWD"] = chdir if chdir
      Open3.capture3(child_env, RbConfig.ruby, exe, *args.map(&:to_s),
                     chdir: chdir || Dir.pwd)
    end

    # Run +block+ inside a tmpdir populated with the named fixtures.
    # All +fixture_paths+ are relative to <tt>spec/fixtures/</tt>.
    #
    #   with_fixture_in_tmpdir("dummy_collection") { ... }
    #   with_fixture_in_tmpdir("collection1.yml",
    #                          "collection_cover.html") { ... }
    #
    # Directories are copied recursively (subtree); files copied as-is.
    # The block runs with +Dir.pwd+ set to the tmpdir; restored on exit.
    def with_fixture_in_tmpdir(*fixture_paths, &block)
      Dir.mktmpdir("rspec-fixture-") do |tmpdir|
        fixture_paths.each do |rel|
          src = File.join("spec/fixtures", rel)
          dst = File.join(tmpdir, rel)
          FileUtils.mkdir_p(File.dirname(dst))
          if File.directory?(src)
            FileUtils.cp_r(File.join(src, "."), dst)
          else
            FileUtils.cp(src, dst)
          end
        end
        Dir.chdir(tmpdir, &block)
      end
    end
  end
end
