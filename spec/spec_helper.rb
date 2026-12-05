# frozen_string_literal: true

require "vcr"

VCR.configure do |config|
  config.cassette_library_dir = "spec/vcr_cassettes"
  config.hook_into :webmock
end

require "simplecov"
SimpleCov.start do
  add_filter "/spec/"
end

require "bundler/setup"

# rhoella's platform builds do not locate the rhoella-cldr data package on
# their own (rhoella/rhoella#57); the sample compiles abort without it.
# Subprocesses (the samples run through the CLI) inherit this.
ENV["RHOELLA_CLDR_DATA"] ||= begin
  File.join(Gem::Specification.find_by_name("rhoella-cldr").gem_dir, "data")
rescue Gem::LoadError
  nil
end

require "rspec-command"
require "metanorma/cli"
require "fileutils"
require "mn2pdf"
require "mnconvert"
require "xml-c14n"

Dir["./spec/support/**/*.rb"].sort.each { |file| require file }

RSpec.shared_context "global helpers" do
  let(:tmp_dir) { Pathname.new(Dir.tmpdir) }
end

RSpec.configure do |config|
  # Enable flags like --only-failures and --next-failure
  config.example_status_persistence_file_path = ".rspec_status"
  config.include Metanorma::ConsoleHelper
  config.include Metanorma::Helper

  # Disable RSpec exposing methods globally on `Module` and `main`
  config.disable_monkey_patching!

  config.expect_with :rspec do |c|
    c.syntax = :expect
  end

  config.before(:suite) do
    # Disable http authentication
    ENV["GIT_TERMINAL_PROMPT"] = "0"
  end

  config.include_context "global helpers"

  config.before(:each) do
  end

  config.after(:suite) do
    ENV["GIT_TERMINAL_PROMPT"] = "1"
  end

  config.include RSpecCommand
end

# rubocop:disable Layout/LineLength
def strip_guid(xml)
  xml.gsub(%r{ id="_[^"]+"}, ' id="_"')
    .gsub(%r{ target="_[^"]+"}, ' target="_"')
    .gsub(%r( href="#_?[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12,13}"), ' href="#_"')
    .gsub(%r( id="[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12,13}"), ' id="_"')
    .gsub(%r( id="ftn[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{13}"), ' id="ftn_"')
    .gsub(%r( id="fn:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{13}"), ' id="fn:_"')
    .gsub(%r( reference="[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"), ' reference="_"')
    .gsub(%r[ src="([^/]+)/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.], ' src="\\1/_.')
    .gsub(%r{<fetched>[^<]+</fetched>}, "<fetched/>")
    .gsub(%r{ schema-version="[^"]+"}, "")
end
# rubocop:enable Layout/LineLength

ASCIIDOC_BLANK_HDR = <<~"HDR"
  = Document title
  Author
  :docfile: test.adoc
  :nodoc:
  :novalid:
  :no-isobib:

HDR

ASCIIDOC_PREAMBLE_HDR = <<~"HDR"
  = Document title
  Author
  :docfile: test.adoc
  :nodoc:
  :novalid:
  :no-isobib:
  :mn-document-class: iso
  :mn-output-extensions: xml,html

HDR

ASCIIDOC_CONFIGURED_HDR = <<~"HDR"
  = Document title
  Author
  :docfile: test.adoc
  :docnumber: 123
  :nodoc:
  :novalid:
  :no-isobib:
  :script: script.html
  :body-font: body-font
  :header-font: header-font
  :monospace-font: monospace-font
  :title-font: title-font
  :i18nyaml: i18n.yaml
  :stem:

  == Scope
  image::spec/assets/rice_image1.png[]

  stem:[1/r]

  [source,ruby]
  ----
  def ruby(x)
    if x < 0 && x > 1
      return
    end
  end
  ----
HDR

ISOXML_BLANK_HDR = <<~"HDR".freeze
  <?xml version="1.0" encoding="UTF-8"?>
  <iso-standard xmlns="http://riboseinc.com/isoxml">
  <bibdata type="article">
    <title>
    </title>
    <title>
    </title>
    <docidentifier>
      <project-number>ISO </project-number>
    </docidentifier>
    <contributor>
      <role type="author"/>
      <organization>
        <name>International Organization for Standardization</name>
        <abbreviation>ISO</abbreviation>
      </organization>
    </contributor>
    <contributor>
      <role type="publisher"/>
      <organization>
        <name>International Organization for Standardization</name>
        <abbreviation>ISO</abbreviation>
      </organization>
    </contributor>
    <script>Latn</script>
    <status>
      <stage>60</stage>
      <substage>60</substage>
    </status>
    <copyright>
      <from>#{Time.new.year}</from>
      <owner>
        <organization>
          <name>International Organization for Standardization</name>
          <abbreviation>ISO</abbreviation>
        </organization>
      </owner>
    </copyright>
    <editorialgroup>
      <technical-committee/>
      <subcommittee/>
      <workgroup/>
    </editorialgroup>
  </bibdata>
  </iso-standard>
HDR

def mock_pdf
  allow(::Mn2pdf).to receive(:convert) do |url, output, _c, _d|
    FileUtils.cp(url.delete('"'), output.delete('"'))
  end
end

def mock_sts
  allow(::MnConvert).to receive(:convert) do |url, opts|
    output = opts[:output_file] || "fake.xml"
    FileUtils.cp(url.delete('"'), output.delete('"'))
  end
end
