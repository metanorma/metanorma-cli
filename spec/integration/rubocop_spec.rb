require "spec_helper"
require "json"
require "open3"
require "rubocop/version"

RSpec.describe RuboCop do
  let(:report) do
    output, errors, status = Open3.capture3(
      "bundle", "exec", "rubocop", "--format", "json",
      "--only", "Performance/Count", "lib/metanorma/cli/version.rb"
    )
    raise errors unless status.success?

    JSON.parse(output)
  end

  it "loads the shared configuration and inspects a Ruby file" do
    expect(report.dig("summary", "inspected_file_count")).to eq(1)
  end
end
