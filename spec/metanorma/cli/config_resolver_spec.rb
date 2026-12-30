# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations
require "spec_helper"
require "tmpdir"
require "thor"

RSpec.describe Metanorma::Cli::ConfigResolver do
  let(:dir) { Dir.mktmpdir("cli-config-") }
  let(:global_path) { File.join(dir, "global.yml") }
  let(:project_path) { File.join(dir, "project.yml") }

  after { FileUtils.rmtree(dir) }

  def write_config(path, cli)
    File.write(path, { "cli" => cli }.to_yaml)
  end

  def resolve(defaults: {}, explicit: {}, env: {}, definitions: {},
              paths: [global_path, project_path])
    described_class.new(defaults: defaults, explicit: explicit,
                        definitions: definitions, env: env,
                        config_paths: paths).resolve
  end

  it "keeps Thor defaults when nothing else sets an option" do
    resolved = resolve(defaults: { install_fonts: true, type: "gb" })

    expect(resolved[:install_fonts]).to be(true)
    expect(resolved[:type]).to eq("gb")
  end

  it "lets the project config override the user config and defaults" do
    write_config(global_path, "type" => "iso", "install_fonts" => false)
    write_config(project_path, "type" => "gb")

    resolved = resolve(defaults: { install_fonts: true })

    expect(resolved[:type]).to eq("gb")
    expect(resolved[:install_fonts]).to be(false)
  end

  it "lets METANORMA_<OPTION> env vars override config files" do
    write_config(project_path, "type" => "iso")
    definitions = {
      type: Thor::Option.new(:type, type: :string),
      strict: Thor::Option.new(:strict, type: :boolean, default: false),
    }

    resolved = resolve(
      definitions: definitions,
      env: { "METANORMA_TYPE" => "gb", "METANORMA_STRICT" => "yes" },
    )

    expect(resolved[:type]).to eq("gb")
    expect(resolved[:strict]).to be(true)
  end

  it "lets an explicit CLI option override env vars and config" do
    write_config(project_path, "type" => "iso")
    definitions = { type: Thor::Option.new(:type, type: :string) }

    resolved = resolve(
      definitions: definitions,
      explicit: { type: "sm4" },
      env: { "METANORMA_TYPE" => "gb" },
    )

    expect(resolved[:type]).to eq("sm4")
  end

  it "ignores reserved env vars that are not option values" do
    definitions = {
      progress: Thor::Option.new(:progress, type: :boolean, default: false),
    }

    resolved = resolve(
      defaults: { progress: false },
      definitions: definitions,
      env: { "METANORMA_PROGRESS" => "plain" },
    )

    expect(resolved[:progress]).to be(false)
  end

  it "parses boolean and numeric env values and rejects bad ones" do
    definitions = {
      strict: Thor::Option.new(:strict, type: :boolean, default: false),
      context_lines: Thor::Option.new(:context_lines, type: :numeric),
    }

    resolved = resolve(
      definitions: definitions,
      env: { "METANORMA_STRICT" => "off",
             "METANORMA_CONTEXT_LINES" => "3" },
    )
    expect(resolved[:strict]).to be(false)
    expect(resolved[:context_lines]).to eq(3)

    expect do
      resolve(definitions: definitions,
              env: { "METANORMA_STRICT" => "maybe" })
    end.to raise_error(Metanorma::Cli::Errors::InvalidArgumentsError,
                       /Invalid boolean/)
  end

  describe ".explicit_options" do
    let(:definitions) do
      {
        type: Thor::Option.new(:type, aliases: "-t", type: :string),
        no_valid: Thor::Option.new(:no_valid, type: :boolean, default: false),
        strict: Thor::Option.new(:strict, type: :boolean, default: false),
      }
    end

    it "classifies only the options given on the command line" do
      explicit = described_class.explicit_options(
        ["-t", "gb", "--no-valid"], definitions
      )

      expect(explicit).to eq(type: "gb", no_valid: true)
    end

    it "returns an empty hash when nothing was given" do
      expect(described_class.explicit_options([], definitions)).to eq({})
    end
  end
end
# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
