require "spec_helper"
require "open3"

RSpec.describe "Spec helper" do
  it "starts coverage without SimpleCov deprecation warnings" do
    Dir.mktmpdir do |dir|
      _, err, status = Open3.capture3(
        RbConfig.ruby, "-I", __dir__, "-rbundler/setup", "-rrspec/core",
        "-rspec_helper", "-e", "SimpleCov.coverage_dir(ARGV.fetch(0))", dir
      )
      expect(status).to be_success, err
      expect(err).not_to include("[DEPRECATION] `SimpleCov.")
    end
  end
end
