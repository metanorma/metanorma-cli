# frozen_string_literal: true

require "bundler"
require "pathname"
require "metanorma/cli/ui"

module Metanorma
  class Flavor
    SUPPORTED_GEMS = [
      "metanorma-iso",
      "metanorma-iec",
      "metanorma-ieee",
      "metanorma-ietf",
      "metanorma-bipm",
      "metanorma-jcgm",
      "metanorma-ribose",
      "metanorma-cc",
      "metanorma-iho",
      "metanorma-jis",
      "metanorma-m3aawg",
      "metanorma-gb",
      "metanorma-generic",
      "metanorma-standoc",
      "metanorma-un",
      "metanorma-ogc",
      "metanorma-itu",
      "metanorma-plateau",
      "metanorma-cie",
      "metanorma-pdfa",
      "metanorma-oiml",
      "metanorma-iala",
    ].freeze

    PRIVATE_SUPPORTED_GEMS = [
      "metanorma-ribose",
      # "metanorma-mpfa",
    ].freeze

    # Bundled metanorma-* gems that are not flavors; they are never
    # require'd by the loader. Everything bundled outside this list and
    # the flavor lists above loads generically, so fully private flavor
    # gems (nist, bsi, ...) work by mere presence in the consumer's
    # bundle — open CLI code never names them.
    NON_FLAVOR_GEMS = %w(
      metanorma
      metanorma-cli
      metanorma-core
      metanorma-standoc
      metanorma-document
      metanorma-utils
      metanorma-mirror
      metanorma-taste
      metanorma-release
      metanorma-acme
    ).freeze

    def self.activate
      new.activate
    end

    def self.load_flavors
      new.load_flavors
    end

    # The bundled flavor gem specs load_flavors would require, resolved
    # without requiring the flavor gems (`metanorma version`).
    def self.flavor_gem_specs
      new.flavor_gem_specs
    end

    # Labels whose constant keeps a capitalised acronym.
    ACRONYM_LABELS = { "un" => "UN", "m3aawg" => "M3AAWG" }.freeze

    # The "Metanorma::Iso" style label of a flavor gem name.
    def self.flavor_label(name)
      short = name.delete_prefix("metanorma-")
      acronym = ACRONYM_LABELS[short]
      return "Metanorma::#{acronym}" if acronym

      parts = short.split(/[-_]/).map(&:capitalize)
      "Metanorma::#{parts.join('::')}"
    end

    def activate
      flavors.each do |flavor_name|
        gem(flavor_name)
      rescue LoadError, MissingSpecError => _e
        Metanorma::Cli::UI.debug("#{flavor_name} is not present!")
      end
    end

    def load_flavors
      require_tastes
      (flavors + bundled_private_flavor_gems).each do |flavor_name|
        require(flavor_name)
      rescue LoadError, NameError => _e
        # NameError: released flavor gems predating the relaton-render 3
        # line raise at require time (e.g. metanorma-ogc 2.x subclassing
        # Relaton::Render::Parse); degrade them like absent flavors
        # instead of crashing every corpus run that bundles them.
        if SUPPORTED_GEMS.include?(flavor_name)
          gem_loading_error(flavor_name)
        else
          # Bundled-but-not-supported metanorma-* gems load best-effort:
          # the bundle pulls in data gems with no top-level entry file
          # (metanorma-ietf-data) and stale releases awaiting their
          # entry-file fix (metanorma-mko 1.1.1 predates the mko entry).
          # Their absence is not the user's error, so stay quiet.
          Metanorma::Cli::UI.debug("#{flavor_name} is not present!")
        end
      end
    end

    def flavor_gem_specs
      specs = bundled_specs
      names = (flavors + bundled_private_flavor_gems).uniq
      names.filter_map do |name|
        spec = specs[name] || installed_spec(name)
        spec if spec && flavor_gem?(spec, name)
      end
    end

    private

    def bundled_specs
      Bundler.load.specs.to_h { |spec| [spec.name, spec] }
    rescue StandardError
      {}
    end

    def installed_spec(name)
      Gem::Specification.find_by_name(name)
    rescue Gem::LoadError
      nil
    end

    # A flavor gem has its own entry file; data gems shipped alongside
    # (metanorma-ietf-data) do not.
    def flavor_gem?(spec, name)
      short = name.delete_prefix("metanorma-")
      lib = Pathname.new(spec.full_gem_path).join("lib")
      lib.join("#{name}.rb").exist? ||
        lib.join("metanorma", "#{short}.rb").exist?
    end

    # Tastes register into Metanorma::Core::Flavors at require time; the
    # registry is the single extension point behind the CLI's taste
    # lookups (flavor dictionary, export-config, compile). Absence of the
    # gem degrades silently, like an absent flavor.
    def require_tastes
      require "metanorma-taste"
    rescue LoadError, NameError
      Metanorma::Cli::UI.debug("metanorma-taste is not present!")
    end

    # Bundled metanorma-* gems outside the public flavor lists and the
    # non-flavor helpers: fully private flavors. Names are discovered
    # from the bundle, never listed here.
    def bundled_private_flavor_gems
      named = flavors + NON_FLAVOR_GEMS
      specs = begin
        Bundler.load.specs
      rescue StandardError
        Gem::Specification.find_all do |spec|
          spec.name.start_with?("metanorma-")
        end
      end
      specs.map(&:name).uniq.select do |name|
        name.start_with?("metanorma-") &&
          !name.start_with?("metanorma-plugin-") && !named.include?(name)
      end
    end

    def flavors
      @flavors ||= begin
        result = [SUPPORTED_GEMS + PRIVATE_SUPPORTED_GEMS].flatten
        result.uniq!
        result
      end
    end

    def gem_loading_error(flavor_name)
      unless PRIVATE_SUPPORTED_GEMS.include?(flavor_name)
        Metanorma::Cli::UI.error(
          "[metanorma] Error: flavor gem #{flavor_name} is not present!",
        )
      end
    end
  end
end

# Activate flavors
Metanorma::Flavor.activate
