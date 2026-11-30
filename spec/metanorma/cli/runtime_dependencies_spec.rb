require "spec_helper"

RSpec.describe "Runtime dependencies" do # rubocop:disable RSpec/DescribeClass
  let(:dependencies) do
    Gem::Specification.load("metanorma-cli.gemspec").runtime_dependencies
  end

  it "requires a Metanorma release that supports JSON" do
    core = dependencies.find { |dependency| dependency.name == "metanorma" }

    expect(core.requirement).to eq(Gem::Requirement.new("~> 2.5.28"))
  end

  it "leaves the eprun dependency with Metanorma core" do
    expect(dependencies.map(&:name)).not_to include("camertron-eprun")
  end
end
