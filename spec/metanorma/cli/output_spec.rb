require "spec_helper"

RSpec.describe Metanorma::Cli::Output do
  let(:out) { StringIO.new }
  let(:err) { StringIO.new }

  before do
    described_class.out = out
    described_class.err = err
  end

  after { described_class.reset! }

  it "routes say and info to the injected out stream" do
    Metanorma::Cli::UI.say("hello")
    Metanorma::Cli::UI.info("working")

    expect(out.string).to eq("hello\n[info]: working\n")
  end

  it "routes warn and error to the injected err stream" do
    Metanorma::Cli::UI.warn("careful")
    Metanorma::Cli::UI.error("broken")

    expect(err.string).to eq("careful\nbroken\n")
  end
end
