# frozen_string_literal: true

# rubocop:disable-next RSpec/ExampleLength, RSpec/MultipleExpectations
RSpec.describe "Config" do
  let(:test_config) { tmp_dir.join(Metanorma::Cli::CONFIG_FILENAME) }
  let(:config_cli) { Metanorma::Cli::Commands::Config.new }

  before do
    FileUtils.rm_f(test_config)
    allow(Metanorma::Cli).to receive(:config_path).and_return(test_config)
  end

  it "get creates config if not exists" do
    output = capture_stdout { config_cli.get("arg1") }

    expect(output).to eq("nil\n")
    expect(File.exist?(test_config)).to be true
  end

  it "print whole config" do
    output = capture_stdout { config_cli.get }

    expect(output).to start_with("---")
    expect(File.exist?(test_config)).to be true
  end

  it "set -> get" do
    config_cli.set("cli.agree_to_terms", "true")

    output = capture_stdout { config_cli.get("cli.agree_to_terms") }

    expect(output).to eq("true\n")
    expect(File.exist?(test_config)).to be true
  end

  it "set -> unset -> get" do
    config_cli.set("cli.agree_to_terms", "true")
    config_cli.unset("cli.agree_to_terms")

    output = capture_stdout { config_cli.get("cli.agree_to_terms") }

    expect(output).to eq("nil\n")
    expect(File.exist?(test_config)).to be true
  end

  describe "resolving options from config files" do
    it "ranks arguments above config files above defaults" do
      config_path = tmp_dir.join("resolver.yml")
      File.write(config_path, <<~YAML)
        ---
        cli:
          type: iso
          install_fonts: false
          agree_to_terms: true
      YAML

      resolved = Metanorma::Cli::ConfigResolver.new(
        defaults: { type: "gb", install_fonts: true },
        explicit: { type: "sm4" },
        config_paths: [config_path],
        env: {},
      ).resolve

      expect(resolved[:type]).to eq("sm4")
      expect(resolved[:install_fonts]).to be(false)
      expect(resolved[:agree_to_terms]).to be(true)
    end
  end
end
