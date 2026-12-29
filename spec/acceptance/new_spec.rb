require "spec_helper"

RSpec.describe "Metanorma" do
  describe "new document" do
    it "creates a new metanorma document" do
      allow(Metanorma::Cli::Generator).to receive(:run)

      command = %w(new -t iso -d standard ./tmp/my-iso-doc)
      _out, err, status = run_cli(command)

      expect(status).to eq(0), err
      expect(Metanorma::Cli::Generator).to have_received(:run)
    end

    context "with :template option" do
      it "downloads the template and create new document" do
        allow(Metanorma::Cli::Generator).to receive(:run)

        command = %w(
          new
          -t csd
          -d standard
          -l https://github.com/metanorma/mn-templates-csd
          ./tmp/my-csd-doc
        )

        _out, err, status = run_cli(command)

        expect(status).to eq(0), err
        expect(Metanorma::Cli::Generator).to have_received(:run)
          .with(
            "./tmp/my-csd-doc",
            doctype: "standard",
            overwrite: nil,
            template: "https://github.com/metanorma/mn-templates-csd",
            type: "csd",
          )
      end
    end
  end
end
