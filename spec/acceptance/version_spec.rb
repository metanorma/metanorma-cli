require "spec_helper"

RSpec.describe "Metanorma" do
  describe "version" do
    def cli_output(*args)
      out, err, status = run_cli(*args)
      expect(status).to eq(0), err
      out
    end

    context "with argument" do
      # rubocop:disable RSpec/MultipleExpectations
      it "display version for that backend" do
        output = cli_output(%w(version -t iso))

        expect(output).to include(
          "Metanorma::Iso #{flavor_gem_version('metanorma-iso')}",
        )
        expect(output).not_to include(
          "Metanorma::Cc #{flavor_gem_version('metanorma-cc')}",
        )
        expect(output).not_to match /html2doc \d\.\d/
      end
      # rubocop:enable RSpec/MultipleExpectations
    end

    context "without any argument" do
      # rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
      it "display version for dependencies" do
        output = cli_output(%w(version))

        expect(output).to include("Metanorma #{flavor_gem_version('metanorma')}")
        expect(output).to include("Metanorma::Cli #{Metanorma::Cli::VERSION}")
        expect(output).to include(
          "Metanorma::Iso #{flavor_gem_version('metanorma-iso')}",
        )
        expect(output).to include(
          "Metanorma::Cc #{flavor_gem_version('metanorma-cc')}",
        )
        expect(output).to include(
          "Metanorma::Ietf #{flavor_gem_version('metanorma-ietf')}",
        )
        expect(output).to match /html2doc \d\.\d/
      end
      # rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations

      it "reports a version for every installed dependency gem" do
        output = cli_output(%w(version))
        missing = installed_dependency_gems
          .reject { |g| output.match?(/^#{Regexp.escape(g)} \d/) }
        expect(missing).to be_empty
      end

      it "reports the renamed lutaml gem, not the retired lutaml-model" do
        output = cli_output(%w(version))

        expect(output).to match(/^lutaml \d+\.\d+\.\d+/)
      end

      it "not raise error about dependencies" do
        _out, err, status = run_cli(%w(version))

        expect(status).to eq(0)
        expect(err).not_to include("is not present")
      end
    end
  end

  # only gems actually present can be expected in the listing: a fresh
  # resolve may legitimately omit some (e.g. emf2svg platform gems)
  def installed_dependency_gems
    Metanorma::Cli::Command::DEPENDENCY_GEMS.select do |g|
      Gem.loaded_specs.key?(g) || gem_installed?(g)
    end
  end

  def flavor_gem_version(name)
    Gem::Specification.find_by_name(name).version
  end

  def gem_installed?(name)
    Gem::Specification.find_by_name(name)
    true
  rescue Gem::LoadError
    false
  end
end
