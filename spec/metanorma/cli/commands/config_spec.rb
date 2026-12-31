RSpec.describe "Config" do
  before :each do
    @test_config = tmp_dir.join(Metanorma::Cli::CONFIG_FILENAME)
    FileUtils.rm_f(@test_config)

    allow(Metanorma::Cli).to receive(:config_path).and_return(@test_config)
    expect(Metanorma::Cli).to receive(:config_path)
  end

  it "get creates config if not exists" do
    config_cli = Metanorma::Cli::Commands::Config.new

    output = capture_stdout { config_cli.get("arg1") }

    expect(output).to eq("nil\n")
    expect(File.exist?(@test_config)).to be true
  end

  it "print whole config" do
    config_cli = Metanorma::Cli::Commands::Config.new

    output = capture_stdout { config_cli.get }

    expect(output).to start_with("---")
    expect(File.exist?(@test_config)).to be true
  end

  it "set -> get" do
    config_cli = Metanorma::Cli::Commands::Config.new

    config_cli.set("cli.agree_to_terms", "true")

    output = capture_stdout { config_cli.get("cli.agree_to_terms") }

    expect(output).to eq("true\n")

    expect(File.exist?(@test_config)).to be true
  end

  it "set -> unset -> get" do
    config_cli = Metanorma::Cli::Commands::Config.new

    config_cli.set("cli.agree_to_terms", "true")
    config_cli.unset("cli.agree_to_terms")

    output = capture_stdout { config_cli.get("cli.agree_to_terms") }

    expect(output).to eq("nil\n")

    expect(File.exist?(@test_config)).to be true
  end

end
