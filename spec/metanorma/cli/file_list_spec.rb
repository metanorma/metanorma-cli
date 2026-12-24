# frozen_string_literal: true

# rubocop:disable RSpec/ExampleLength
require "spec_helper"
require "tmpdir"

RSpec.describe Metanorma::Cli::FileList do
  describe ".read" do
    let(:list_dir) { Pathname.new(Dir.mktmpdir("file-list")) }

    after { list_dir.rmtree }

    def write_list(contents)
      path = list_dir.join("shard.txt")
      path.write(contents)
      path.to_s
    end

    it "returns the listed documents in list order" do
      list = write_list(<<~LIST)
        sources/sm3-zh/gmt-0004-zh.adoc
        sources/sm4-en/gmt-0002-en.adoc
        sources/sm2-zh/gmt-0003-1-zh.adoc
      LIST

      expected = ["sources/sm3-zh/gmt-0004-zh.adoc",
                  "sources/sm4-en/gmt-0002-en.adoc",
                  "sources/sm2-zh/gmt-0003-1-zh.adoc"]

      expect(described_class.read(list)).to eq(expected)
    end

    it "keeps a repeated listing, so a shard keeps its own accounting" do
      list = write_list("sources/sm3-zh/gmt-0004-zh.adoc\n" * 2)

      expect(described_class.read(list).size).to eq(2)
    end

    it "ignores blank lines, comment lines and padding" do
      list = write_list(<<~LIST)
        # shard 0 of 4 - GM/T 0004 (SM3)
        sources/sm3-zh/gmt-0004-zh.adoc

          sources/sm3-en/gmt-0004-en.adoc
        #  ^ padded on purpose
      LIST

      expected = ["sources/sm3-zh/gmt-0004-zh.adoc",
                  "sources/sm3-en/gmt-0004-en.adoc"]

      expect(described_class.read(list)).to eq(expected)
    end

    it "raises FileNotFoundError for a missing file list" do
      missing = list_dir.join("no-such-list.txt").to_s

      expect { described_class.read(missing) }
        .to raise_error(Metanorma::Cli::Errors::FileNotFoundError,
                        /no-such-list\.txt/)
    end

    it "raises EmptyFileListError for a list of comments and blanks" do
      list = write_list("# nothing to compile in this shard\n\n")

      expect { described_class.read(list) }
        .to raise_error(Metanorma::Cli::Errors::EmptyFileListError,
                        /lists no documents/)
    end
  end
end
# rubocop:enable RSpec/ExampleLength
