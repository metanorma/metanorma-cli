require "spec_helper"

RSpec.describe "Metanorma" do
  describe "diff" do
    let(:fixtures) { File.join(Dir.pwd, "spec", "fixtures", "diff") }

    it "prints Equivalent and exits zero for equivalent documents" do
      out, err, status = run_cli(
        "diff", File.join(fixtures, "base.xml"),
        File.join(fixtures, "cosmetic.xml")
      )
      expect(status).to eq(0)
      expect(err).to eq("")
      expect(out).to include("Equivalent")
    end

    it "exits non-zero for semantically different documents" do
      out, err, status = run_cli(
        "diff", File.join(fixtures, "base.xml"),
        File.join(fixtures, "changed.xml"), "--no-color"
      )
      expect(status).to eq(1)
      expect(err).to eq("")
      expect(out).not_to be_empty
    end
  end
end
