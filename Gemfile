Encoding.default_external = Encoding::UTF_8
Encoding.default_internal = Encoding::UTF_8

source "https://rubygems.org"

gemspec

group :development do
  gem "debug"
  gem "pry"
  gem "rake"
  gem "rspec"
  gem "rspec-command"
  gem "rspec-core"
  # The generated .rubocop.yml uses the plugin API. Use CI's gems as floors.
  gem "rubocop", ">= 1.72.2"
  gem "rubocop-performance", ">= 1.24.0"
  gem "rubocop-rake", ">= 0.7.1"
  gem "rubocop-rspec", ">= 3.10.2"
  gem "sassc-embedded"
  gem "simplecov"
  gem "vcr"
  gem "webmock"
  gem "xml-c14n"
end

begin
  eval_gemfile("Gemfile.devel")
rescue StandardError
  nil
end
