require "open3"

RSpec.describe "Repository artifacts" do # rubocop:disable RSpec/DescribeClass
  it "keeps generated compile error reports out of the repository" do
    paths, status = Open3.capture2("git", "ls-files", "-z", "--",
                                   ":(top,glob)????-??-??-error.log",
                                   ":(top)metanorma.err.html")
    raise "Could not list tracked artifacts" unless status.success?

    expect(paths.split("\0").select { |path| File.exist?(path) }).to be_empty
  end
end
