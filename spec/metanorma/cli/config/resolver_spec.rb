# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength, RSpec/MultipleExpectations

require "spec_helper"

# A real Thor command carrying the option types the CLI declares.
class ThorWithConfigTestCommand < Metanorma::Cli::ThorWithConfig
  class_option :flag, type: :boolean, default: true
  class_option :name, default: "default"
  class_option :count, type: :numeric
  class_option :progress, type: :boolean, default: false
end

RSpec.describe Metanorma::Cli::Config::Resolver do
  let(:dir) { Dir.mktmpdir("config-resolver-") }
  let(:global_config) { File.join(dir, "global.yml") }
  let(:local_config) { File.join(dir, "local.yml") }
  let(:definitions) { ThorWithConfigTestCommand.class_options }

  after { FileUtils.rmtree(dir) }

  def write_config(path, cli_values)
    File.write(path, { "cli" => cli_values }.to_yaml)
  end

  def resolver(defaults: {}, explicit: {}, env: {})
    described_class.new(
      defaults: defaults, definitions: definitions, explicit: explicit,
      env: env, config_paths: [global_config, local_config]
    )
  end

  describe "#resolve precedence" do
    it "applies defaults < global < local < env < explicit" do
      write_config(global_config, "name" => "global", "flag" => false)
      write_config(local_config, "name" => "local")
      env = { "METANORMA_NAME" => "env" }

      resolved = resolver(
        defaults: { name: "default", flag: true },
        explicit: { name: "explicit" }, env: env
      ).resolve

      expect(resolved[:name]).to eq("explicit")
      expect(resolved[:flag]).to be(false)
    end

    it "lets the local config beat the global config" do
      write_config(global_config, "name" => "global")
      write_config(local_config, "name" => "local")

      resolved = resolver(defaults: { name: "default" }).resolve

      expect(resolved[:name]).to eq("local")
    end

    it "lets an env var beat the config files" do
      write_config(local_config, "name" => "local")

      resolved = resolver(
        defaults: { name: "default" },
        env: { "METANORMA_NAME" => "env" },
      ).resolve

      expect(resolved[:name]).to eq("env")
    end

    it "keeps the Thor default when nothing overrides it" do
      resolved = resolver(defaults: { name: "default" }).resolve

      expect(resolved[:name]).to eq("default")
    end

    it "does not let a config file override an explicit flag" do
      write_config(local_config, "flag" => true)

      resolved = resolver(
        defaults: { flag: false }, explicit: { flag: false },
      ).resolve

      expect(resolved[:flag]).to be(false)
    end

    it "returns indifferent access options" do
      resolved = resolver(defaults: { name: "default" }).resolve

      expect(resolved[:name]).to eq("default")
      expect(resolved["name"]).to eq("default")
    end

    it "reads the cli: section only and tolerates an absent or bad file" do
      File.write(global_config, "other: 1\n")
      File.write(local_config, "not: [valid")

      resolved = resolver(defaults: { name: "default" }).resolve

      expect(resolved[:name]).to eq("default")
    end
  end

  describe "#env_values" do
    it "parses boolean values" do
      %w[true TRUE 1 yes on].each do |value|
        env = { "METANORMA_FLAG" => value }
        expect(resolver(env: env).env_values).to eq(flag: true)
      end
      %w[false 0 no off].each do |value|
        env = { "METANORMA_FLAG" => value }
        expect(resolver(env: env).env_values).to eq(flag: false)
      end
    end

    it "rejects an invalid boolean value" do
      env = { "METANORMA_FLAG" => "maybe" }

      expect { resolver(env: env).env_values }
        .to raise_error(Metanorma::Cli::Errors::InvalidArgumentsError,
                        /Invalid boolean value for METANORMA_FLAG/)
    end

    it "parses numeric values" do
      env = { "METANORMA_COUNT" => "7" }

      expect(resolver(env: env).env_values).to eq(count: 7)
    end

    it "rejects an invalid numeric value" do
      env = { "METANORMA_COUNT" => "many" }

      expect { resolver(env: env).env_values }
        .to raise_error(Metanorma::Cli::Errors::InvalidArgumentsError,
                        /Invalid numeric value for METANORMA_COUNT/)
    end

    it "reads string values as given" do
      env = { "METANORMA_NAME" => "from-env" }

      expect(resolver(env: env).env_values).to eq(name: "from-env")
    end

    it "ignores reserved non-option env vars" do
      env = { "METANORMA_PROGRESS" => "plain",
              "METANORMA_RACTOR_WORKERS" => "4" }

      expect(resolver(env: env).env_values).to eq({})
    end

    it "ignores env vars for undeclared options" do
      env = { "METANORMA_UNKNOWN" => "yes", "OTHER" => "1" }

      expect(resolver(env: env).env_values).to eq({})
    end
  end

  describe ".explicit_options" do
    it "classifies only the switches the caller gave" do
      tokens = ["--no-flag", "--name", "cli", "--count=3"]

      explicit = described_class.explicit_options(tokens, definitions)

      expect(explicit).to eq(flag: false, name: "cli", count: 3)
    end

    it "returns an empty hash without tokens" do
      expect(described_class.explicit_options([], definitions)).to eq({})
    end
  end

  describe Metanorma::Cli::ThorWithConfig do
    around do |example|
      saved = ENV.to_h
      example.run
    ensure
      ENV.replace(saved)
    end

    it "resolves options once from defaults, env and explicit tokens" do
      ENV["METANORMA_NAME"] = "env"
      ENV["METANORMA_PROGRESS"] = "plain"
      command = ThorWithConfigTestCommand.new(
        [], ["--name", "cli"], {}
      )

      options = command.options

      expect(options[:name]).to eq("cli")
      expect(options[:flag]).to be(true)
      expect(options[:progress]).to be(false)
      expect(command.options).to equal(options)
    end

    it "lets an explicit --no-flag override METANORMA_FLAG" do
      ENV["METANORMA_FLAG"] = "true"
      command = ThorWithConfigTestCommand.new([], ["--no-flag"], {})

      expect(command.options[:flag]).to be(false)
    end
  end
end

# rubocop:enable RSpec/ExampleLength, RSpec/MultipleExpectations
