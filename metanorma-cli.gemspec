lib = File.expand_path("lib", __dir__)
$LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)
require "metanorma/cli/version"

Gem::Specification.new do |spec|
  spec.name          = "metanorma-cli"
  spec.version       = Metanorma::Cli::VERSION
  spec.authors       = ["Ribose Inc."]
  spec.email         = ["open.source@ribose.com"]

  spec.summary       = "Metanorma is the standard of standards; the metanorma" \
                       " gem allows you to create any standard document type" \
                       " supported by Metanorma."
  spec.description   = "Executable to process any Metanorma standard."
  spec.homepage      = "https://www.metanorma.com"
  spec.license       = "BSD-2-Clause"

  spec.extra_rdoc_files = %w[README.adoc LICENSE CODE_OF_CONDUCT.md]
  spec.files         = Dir["{lib,bin,exe,docs}/**/*"] \
                     + Dir["templates/base/**/*"] \
                     + %w[Gemfile Rakefile i18n.yaml metanorma-cli.gemspec]
  spec.bindir        = "exe"
  spec.executables   = spec.files.grep(%r{^exe/}) { |f| File.basename(f) }

  spec.require_paths = ["lib"]
  spec.required_ruby_version = Gem::Requirement.new(">= 3.3.0")

  spec.add_dependency "canon", ">= 0.2.12"
  spec.add_dependency "expressir", "~> 2.5.0"
  spec.add_dependency "fontist", "~> 3.0.32"
  spec.add_dependency "fractor", "~> 0.1.14"
  spec.add_dependency "git", "~> 6.0"
  spec.add_dependency "metanorma", "~> 3.6.0", ">= 3.6.19"
  spec.add_dependency "metanorma-plugin-glossarist", "~> 0.5"
  spec.add_dependency "metanorma-plugin-plantuml", "~> 1.0.0"
  spec.add_dependency "lutaml", "~> 0.12.20"
  spec.add_dependency "metanorma-bipm", "~> 2.9.9"
  spec.add_dependency "metanorma-cc", "~> 2.9.8"
  spec.add_dependency "metanorma-cie", "~> 0.1.0"
  spec.add_dependency "metanorma-gb", "~> 1.5.26"
  spec.add_dependency "metanorma-iec", "~> 2.9.9"
  spec.add_dependency "metanorma-ieee", "~> 1.7.9"
  spec.add_dependency "metanorma-ietf", "~> 3.7.29"
  spec.add_dependency "metanorma-iho", "~> 1.4.16"
  spec.add_dependency "metanorma-iso", "~> 3.5.61"
  spec.add_dependency "metanorma-itu", "~> 2.9.15"
  spec.add_dependency "metanorma-jcgm", "~> 0.1.0"
  spec.add_dependency "metanorma-jis", "~> 1.2.13"
  spec.add_dependency "metanorma-m3aawg", "~> 2.2.11"
  spec.add_dependency "metanorma-ogc", "~> 2.10.7"
  spec.add_dependency "metanorma-oiml", "~> 0.1.13"
  spec.add_dependency "metanorma-iala", ">= 0.1.0"
  # PDF Association documents (:mn-document-class: pdfa). 0.1.0 is the
  # initial gem cut (unreleased; the Gemfile pins the repository until
  # the first release lands).
  spec.add_dependency "metanorma-pdfa", ">= 0.1.0"
  spec.add_dependency "metanorma-plateau", "~> 1.3.13"
  spec.add_dependency "metanorma-plugin-lutaml", "~> 0.7.97"
  spec.add_dependency "metanorma-release", "~> 0.2.28"
  spec.add_dependency "metanorma-ribose", "~> 2.9.5"
  spec.add_dependency "metanorma-taste", "~> 1.1.32"
  spec.add_dependency "metanorma-un", "~> 0.12.30"
  spec.add_dependency "relaton", "~> 3.1.30"
  spec.add_dependency "socksify"
  spec.add_dependency "suma", "~> 0.5.72"
  spec.add_dependency "thor"
  spec.add_dependency "uri"
  spec.add_dependency "uuidtools"
end
