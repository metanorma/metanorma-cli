# frozen_string_literal: true

module Metanorma
  module Cli
    # Seals, in the main Ractor, the flavor namespaces the Ractor worker
    # pool is about to compile.
    #
    # A worker Ractor cannot resolve a flavor's lazy autoloads itself: the
    # module that declares them was created by the main Ractor, and Ruby
    # 4.1 raises Ractor::IsolationError when another Ractor reads a
    # constant it owns (e.g. Metanorma::Gb::CitationStyle::STYLES).
    # Metanorma::Compile::RactorSeal.seal! resolves and freezes only the
    # flavors it is told about (seal_flavors! / seal!(flavors:);
    # metanorma 3.7.0), so the pool host names the flavors its jobs
    # compile before spawning workers. An engine without that API seals
    # only the namespaces already loaded: call its no-argument seal!.
    module FlavorSeal
      class << self
        # @param flavors [Array<String, nil>, String, nil] the flavor names
        #   the pool will compile (e.g. the compile `type` option); a blank
        #   list, or one naming no flavor the engine registered, seals
        #   every registered flavor.
        def seal!(flavors)
          seal = Metanorma::Compile::RactorSeal
          return seal.seal! unless seal.respond_to?(:seal_flavors!)

          seal.seal!(flavors: resolve(flavors))
        end

        private

        # Never hand seal_flavors! an empty list when the engine knows its
        # flavors: an empty list seals nothing and leaves every flavor
        # autoload to the workers.
        def resolve(flavors)
          names = known_flavors(flavors)
          names.empty? ? registered_flavors : names
        end

        def known_flavors(flavors)
          table = flavor_table
          return [] unless table

          Array(flavors).flatten.compact.map(&:to_s).reject(&:empty?)
            .select { |name| table.canonical(name) || table.find_by_name(name) }
        end

        def registered_flavors
          table = flavor_table
          table ? table.map(&:name) : []
        end

        def flavor_table
          return unless defined?(Metanorma::Core::Flavors)

          Metanorma::Core::Flavors.table
        end
      end
    end
  end
end
