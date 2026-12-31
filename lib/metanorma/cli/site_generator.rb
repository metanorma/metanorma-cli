# frozen_string_literal: true

require "yaml"
require "pathname"
require "fileutils"
require "digest"
require "metanorma/site_manifest"

module Metanorma
  module Cli
    class SiteGenerator
      DEFAULT_RELATON_COLLECTION_INDEX = "documents.xml"
      DEFAULT_ASSET_FOLDER = "documents"
      DEFAULT_SITE_INDEX = "index.html"
      DEFAULT_CONFIG_FILE = "metanorma.yml"
      CLOSURE_STAMP_DIR = ".metanorma-closure"
      CLOSURE_STAMP_SUFFIX = ".sha256"
      STAMP_PATH_DOT_SEGMENTS = ["..", "."].freeze

      # rubocop:disable-next Metrics/AbcSize, Metrics/MethodLength
      def initialize(source_path, options = {}, compile_options = {})
        @collection_queue = []
        @source_path = find_realpath(source_path)
        @site_path = Pathname.new(
          options.fetch(:output_dir, Commands::Site::SITE_OUTPUT_DIRNAME),
        )

        @asset_folder = options.fetch(:asset_folder, DEFAULT_ASSET_FOLDER).to_s
        @relaton_collection_index = options.fetch(
          :collection_name,
          DEFAULT_RELATON_COLLECTION_INDEX,
        )

        @manifest_file = find_realpath(options.fetch(:config, default_config))
        @template_dir = options.fetch(:template_dir, template_data("path"))
        @stylesheet = options.fetch(:stylesheet, template_data("stylesheet"))
        @output_filename_template = options.fetch(
          :output_filename_template,
          template_data("output_filename"),
        )

        # Determine base path for stylesheet & template files
        # If the file path is relative, it is relative to the directory
        # containing the site manifest file.
        # If site manifest file is not provided, then it is relative to the
        # current directory.
        @base_path = if manifest_file.nil?
                       Pathname.pwd
                     else
                       Pathname.new(manifest_file).parent
                     end

        @compile_options = compile_options
        # Change-aware builds (metanorma-cli#495, #605): collections and
        # loose documents whose sources did not change since REF keep their
        # existing output.
        @changed_since = options[:changed_since]

        # Resolve the output formats to generate: CLI `--extensions` (a
        # comma-separated string in compile_options) takes precedence over the
        # manifest `extensions:` list; empty means "all formats the flavor
        # supports" (the historical default).  Remove it from @compile_options
        # so it is injected explicitly and not double-handled downstream.
        @extensions = resolve_extensions
        @compile_options.delete(:extensions)
      end

      def self.generate!(source, options = {}, compile_options = {})
        new(source, options, compile_options).generate!
      end

      def generate!
        return generate_via_suma if schema_site?

        ensure_site_asset_directory!

        # compile individual document files
        compile_files!(select_source_files)

        site_directory = asset_directory.parent

        # actually compile collection file(s)
        compile_collections!

        build_site_index(site_directory)
      end

      private

      attr_reader :source_path, :asset_folder, :asset_directory, :site_path,
                  :manifest_file, :relaton_collection_index, :stylesheet,
                  :template_dir,
                  :output_filename_template,
                  :base_path

      # Schema-bearing manifests build through the suma pipeline, which
      # compiles the schemas the manifests attach as documents.
      def schema_site?
        @schema_site ||= !manifest_file.nil? &&
          SchemaSiteDetector.new(manifest_file.to_s).schema_bearing?
      end

      def generate_via_suma
        Dir.chdir(source_path) do
          ::Suma::Processor.new(
            metanorma_yaml_path: manifest_file.to_s,
            schemas_all_path: schemas_all_path,
            output_directory: site_path.to_s,
            no_valid: @compile_options[:novalid] == true,
          ).run
        end
      end

      def schemas_all_path
        manifest_path = manifest_file.to_s
        File.join(File.dirname(manifest_path),
                  File.basename(manifest_path).gsub("metanorma", "schemas"))
      end

      def build_site_index(site_directory)
        Dir.chdir(site_directory) do
          build_collection_file!(relaton_collection_index)
          convert_to_html_page!(relaton_collection_index, DEFAULT_SITE_INDEX)
        end
      end

      def find_realpath(path)
        Pathname.new(path).realpath if path
      rescue Errno::ENOENT
        path
      end

      def default_config
        default_file = Pathname.pwd.join(DEFAULT_CONFIG_FILE)
        default_file if File.exist?(default_file)
      end

      # @return [Array<Pathname>] the list of ADOC source files
      def select_source_adoc_files
        select_source_files do |source_path|
          source_path.glob("**/*.adoc")
        end
      end

      # @return [Array<Pathname>] the list of YAML/XML source files
      def select_source_collection_files
        select_source_files do |source_path|
          source_path.glob("**/*.{yaml,yml,xml}")
        end.select do |f|
          collection_file?(f)
        end
      end

      # Select source files from the manifest if available, otherwise
      # select all .adoc files in the source directory.
      # If a block is given, yield the source directory to the block.
      #
      # @return [Array<Pathname>] the list of source files
      # @yieldparam source [Pathname] the source directory
      # @yieldreturn [Array<Pathname>] the list of source files
      # @example
      #  select_source_files do |source|
      #    source.glob("**/*.adoc")
      #  end
      #  # => [#<Pathname:source/1.adoc>, #<Pathname:source/2.adoc>]
      #
      def select_source_files(&block)
        files = source_from_manifest
        files = default_source_files(block) if files.empty?
        unique_source_files(files)
      end

      def default_source_files(block)
        block ? block.call(source_path) : source_path.glob("**/*.adoc")
      end

      def unique_source_files(files)
        result = files.flatten
        result.uniq!
        result.reject!(&:directory?)
        result
      end

      # @dependency: files (YAML, XML, RXL) in asset_directory's parent, from
      # #compile_files! and #compile_collections!
      #
      # This looks for collection artifacts from the `collections`
      # sub-directory, and individual document artifacts from the `documents`
      # sub-directory.
      #
      # @output: documents.xml in site_path
      #
      # Individual document files are concatenated first; target_path must be
      # relative to PWD, since RelatonFile.concatenate resolves relative
      # paths against it.
      #
      # @param relaton_collection_index_filename [String] the name of the
      # collection index file (usually documents.xml), but can be changed
      # through the :collection_name option
      def build_collection_file!(relaton_collection_index_filename)
        collection_path = site_path.join(relaton_collection_index_filename)
        UI.info("Building collection file: #{collection_path} ...")
        target_path = asset_directory.parent.relative_path_from(Pathname.pwd)
        relaton_cli!
        Relaton::Cli::RelatonFile.concatenate(
          target_path.to_s, relaton_collection_index_filename,
          title: manifest[:collection_name],
          organization: manifest[:collection_organization]
        )
      end

      # Compile the loose documents of the site through the compile
      # pipeline (Compile::Runner). Collection files are queued for the
      # collection renderer instead. Raises FatalCompilationError when any
      # document failed to compile.
      #
      # @dependency: files in source_path, from #select_source_files
      # @output: files in asset_folder
      def compile_files!(files)
        jobs = compile_jobs(files)
        results = run_compile(jobs)
        results.each { |result| copy_images_for(result.file) }
        errors = results.flat_map(&:errors)
        raise Errors::FatalCompilationError, errors unless errors.empty?

        copy_reused_images(files, results)
        record_closure_stamps(files)
      end

      def copy_reused_images(files, results)
        compiled = results.map { |result| result.file.to_s }
        files.each do |file|
          copy_images_for(file) unless compiled.include?(file.to_s)
        end
      end

      def record_closure_stamps(files)
        files.each do |file|
          record_closure_stamp(file) unless collection_file?(file)
        end
      end

      def compile_jobs(files)
        @compile_outdirs = {}
        files.filter_map { |file_path| compile_job(file_path) }
      end

      def compile_job(file_path)
        if collection_file?(file_path)
          @collection_queue << file_path
          return nil
        end

        outdir = ensure_site_asset_output_sub_directory!(file_path)
        @compile_outdirs[file_path.to_s] = outdir
        return nil if reuse_unchanged_document?(file_path, outdir)

        UI.info("Compiling #{file_path} ...")
        Compile::Job.new(file: file_path,
                         options: compile_file_options(file_path, outdir))
      end

      # Change-aware site builds (metanorma-cli#605): an unchanged loose
      # document keeps the output it already has in the site output
      # directory and is not compiled again. A document whose output is
      # missing is compiled anyway, so the site index never links an absent
      # document. Source changes follow the collection renderer's git
      # semantics (Metanorma::Collection::ChangeSet): the document, its
      # includes/embeds/globs, update-records registers and referenced local
      # assets all count. A document whose input closure has unresolved
      # dependencies is rebuilt and diagnosed; a closure-digest stamp
      # (compile options + toolchain) differing from the recorded one also
      # forces a rebuild (metanorma#2140).
      def reuse_unchanged_document?(file_path, outdir)
        cs = change_set
        return false unless cs
        return false if cs.changed?(file_path.to_s)
        return false unless document_output_exists?(file_path, outdir)
        return false if unresolved_dependencies?(cs, file_path)
        return false if closure_digest_changed?(file_path)

        UI.info("#{file_path} unchanged since #{@changed_since}, " \
                "keeping its output")
        true
      end

      def unresolved_dependencies?(change_set, file_path)
        return false unless change_set.respond_to?(:unresolved)

        entries = change_set.unresolved(file_path.to_s)
        entries.empty? and return false
        targets = entries.map do |entry|
          "#{entry[:directive]}::#{entry[:target]}"
        end.uniq
        UI.warn("Cannot resolve input dependencies for #{file_path}: " \
                "#{targets.join(', ')}; compiling it")
        true
      end

      # The complete input closure of a loose document: sources, resolved
      # include/embed/glob closure, update registers, local assets, compile
      # options and toolchain versions (metanorma#2140). Nil when the
      # installed metanorma gem predates Metanorma::Collection::InputClosure.
      def closure_for(file_path)
        return nil unless defined?(::Metanorma::Collection::InputClosure)

        ::Metanorma::Collection::InputClosure.new(
          file_path.to_s,
          root: closure_root,
          compile_options: closure_compile_options(file_path),
        )
      end

      # The compile's asset anchor (Asciidoctor base_dir): CLI compiles
      # default to the working directory unless --base-dir was given.
      def closure_root
        (@compile_options[:base_dir] || @compile_options["base_dir"] ||
          Dir.pwd).to_s
      end

      def closure_compile_options(file_path)
        options = @compile_options.dup
        options[:format] = :asciidoc
        options[:site_generate] = true
        options[:output_filename_template] = @output_filename_template
        options[:extensions] = @extensions unless @extensions.empty?
        options[:baseassetpath] = Pathname.new(file_path.to_s).dirname.to_s
        options
      end

      def closure_digest_changed?(file_path)
        closure = closure_for(file_path)
        return false unless closure

        stamp = closure_stamp_path(file_path)
        File.file?(stamp) or return false
        File.read(stamp, encoding: "UTF-8").strip != closure.digest
      rescue SystemCallError
        false
      end

      def record_closure_stamp(file_path)
        return unless @changed_since

        closure = closure_for(file_path)
        return unless closure

        stamp = closure_stamp_path(file_path)
        stamp.dirname.mkpath
        File.write(stamp, "#{closure.digest}\n", encoding: "UTF-8")
      rescue SystemCallError
        nil
      end

      def closure_stamp_path(file_path)
        root = asset_directory.parent.join(CLOSURE_STAMP_DIR)
        relative = closure_stamp_relative_path(file_path)
        Pathname.new(
          "#{root.join(*relative.each_filename.to_a)}#{CLOSURE_STAMP_SUFFIX}",
        )
      end

      def closure_stamp_relative_path(file_path)
        path = Pathname.new(file_path.to_s)
        relative = path.relative_path_from(source_path)
        parts = relative.each_filename.to_a
        if parts.empty? || parts.intersect?(STAMP_PATH_DOT_SEGMENTS)
          return external_stamp_relative_path(path)
        end

        relative
      rescue ArgumentError
        external_stamp_relative_path(Pathname.new(file_path.to_s))
      end

      def external_stamp_relative_path(path)
        tag = Digest::SHA256.hexdigest(path.to_s)[0, 8]
        Pathname.new("_external").join("#{path.basename}-#{tag}")
      end

      def document_output_exists?(file_path, outdir)
        outdir.join(file_path.sub_ext(".html").basename).file?
      end

      def change_set
        return @change_set if defined?(@change_set)

        @change_set = build_change_set
      end

      def build_change_set
        return unless @changed_since

        Cli::Collection.validate_changed_since!(@changed_since)
        ::Metanorma::Collection::ChangeSet.for(@changed_since, source_path)
      end

      def run_compile(jobs)
        return [] if jobs.empty?

        Metanorma::Cli.load_flavors
        FlavorSeal.seal!(job_flavors(jobs)) if
          Compile::PoolExecutor.applicable?(jobs.size)
        Compile::Runner.new.run(jobs)
      end

      # Incorporate output_filename_template so the output file can be
      # named as desired, using liquid template and Relaton LiquidDrop.
      def compile_file_options(file_path, outdir)
        @compile_options.merge(
          output_filename_template: output_filename_template,
          format: :asciidoc,
          output_dir: outdir,
          site_generate: true,
          baseassetpath: Pathname.new(file_path.to_s).dirname.to_s,
          **extensions_option,
        )
      end

      def copy_images_for(file)
        outdir = @compile_outdirs[file.to_s] or return

        copy_local_images!(file, outdir)
      end

      # A compiled page that references images by relative path (documents
      # compiled with data-URI embedding disabled) needs those files beside
      # it in the site output.
      def copy_local_images!(source_file, outdir)
        source_dir = Pathname.new(source_file.to_s).dirname
        outdir.glob("**/*.html").each do |html|
          html.read.scan(/\ssrc="([^"]+)"/).flatten.each do |ref|
            copy_local_image(source_dir, outdir, ref)
          end
        end
      end

      def copy_local_image(source_dir, outdir, ref)
        ref = ref.sub(/[?#].*\z/, "")
        ref.match?(/\A(?!data:|https?:|\/\/|\/|#)/) or return
        source = source_dir.join(ref)
        return unless source.file?

        target = outdir.join(ref)
        target.dirname.mkpath
        FileUtils.cp(source, target)
      end

      # The flavors a site compile's pooled jobs name outright: the site
      # compile options carry no flavor (`site generate` has no `-t`
      # type; each document declares its own), so this is normally empty
      # and FlavorSeal seals every registered flavor.
      def job_flavors(jobs)
        jobs.filter_map { |job| job.options[:type] || job.options["type"] }
      end

      # Relaton::Cli lazy-loads in the consolidated relaton gem; require its
      # home before use (the standalone relaton-cli gem loaded everything at
      # boot, which this used to rely on).
      def relaton_cli!
        require "relaton/cli"
      end

      # Given a path, return the full path if it is not nil.
      # If the path is absolute, return the path as is.
      # If the path is relative, return the path relative to the base path.
      # @param some_path [String, nil] the path to be converted to full path
      # @return [String, nil] the full path
      def full_path_for(some_path)
        if some_path.nil?
          nil
        elsif Pathname.new(some_path).absolute?
          some_path
        elsif !base_path.nil?
          base_path.join(some_path)
        end
      end

      # @dependency: documents.xml from #build_collection_file!
      # @output: index.html in site_path
      def convert_to_html_page!(relaton_index_filename, page_name)
        UI.info("Generating html site in #{site_path} ...")

        relaton_cli!
        Relaton::Cli::XMLConvertor.to_html(
          relaton_index_filename,
          full_path_for(stylesheet),
          full_path_for(template_dir),
        )

        Pathname.new(relaton_index_filename).sub_ext(".html").rename(page_name)
      end

      def template_data(node)
        manifest[:template]&.public_send(node.to_s)
      end

      def manifest
        @manifest ||= config_from_manifest || {
          files: [],
          collection_name: "",
          collection_organization: "",
        }
      end

      def config_from_manifest
        if manifest_file
          manifest_config(
            Metanorma::SiteManifest::Base.from_yaml(
              File.read(manifest_file.to_s),
            ),
          )
        end
      end

      # rubocop:disable-next Metrics/MethodLength
      def manifest_config(manifest_model)
        mn = manifest_model&.metanorma
        collection = mn.collection
        {
          files: Array(mn&.source&.files),
          template: mn&.template,
          extensions: Array(mn&.extensions),
          collection_name: collection.name,
          collection_organization: collection.organization,
        }
      rescue NoMethodError
        raise Errors::InvalidManifestFileError.new("Invalid manifest file")
      end

      # @return [Array<String>] the output formats to generate, resolved from
      # the CLI `--extensions` flag (highest precedence) then the manifest
      # `extensions:` list.  Empty array means "all formats" (no filtering).
      def resolve_extensions
        cli = cli_extensions
        cli.empty? ? (manifest[:extensions] || []) : cli
      end

      def cli_extensions
        cli = @compile_options[:extensions]
        cli = cli.split(",") if cli.is_a?(String)
        Array(cli).map(&:strip).reject(&:empty?)
      end

      # Restrict output formats when extensions were requested (CLI or
      # manifest); Compiler turns this into `extension_keys`.  Empty means no
      # filtering (all formats the flavor supports).
      def extensions_option
        return {} if @extensions.empty?

        { extensions: @extensions.join(",") }
      end

      def source_from_manifest
        @source_from_manifest ||= manifest[:files].map do |source_file|
          manifest_source(source_file)
        end.flatten
      end

      def manifest_source(source_file)
        file_path = source_path.join(source_file)
        return source_path.glob(source_file) if file_path.to_s.include?("*")

        file_path
      end

      # Use 'realpath' throughout to ensure consistency with file paths,
      # especially with temporary directories generated in RSpec.
      def ensure_site_asset_directory!
        asset_path = site_path.join(asset_folder)
        @asset_directory = Pathname.pwd.join(asset_path)
        @asset_directory.mkpath
        @asset_directory = @asset_directory.realpath
        @asset_directory
      end

      # TODO: spec
      def ensure_site_asset_output_sub_directory!(source)
        sub_directory = Pathname.new(
          source.to_s.gsub(@source_path.to_s, ""),
        ).dirname.to_s
        sub_directory.gsub!("/sources", "")
        sub_directory.sub!(%r{^/}, "")

        outdir = asset_directory.join(sub_directory)
        outdir.mkpath

        outdir
      end

      # @param source [Pathname] the source file
      def collection_file?(source)
        [".yml", ".yaml", ".xml"].include?(source.extname&.downcase)
      end

      # Compile each collection file encountered in the site manifest file.
      #
      # The collection files are compiled into the `collections` sub-directory
      # under the asset_directory.  The output folder specified in each of the
      # collections will be relative to this `collections` folder.
      #
      # Putting the files under the asset_directory is important because
      # the collection files are used to generate the collection index file
      # and the HTML page.  It is what `Relaton::Cli::RelatonFile.concatenate`
      # uses to find all artifacts and generate the correct links for them on
      # the site index.
      #
      # Potential conflicts considered:
      # On the one hand, each individual collection.yml specifies its own
      # output folder.  This has to be respected.
      #
      # On the other hand, the output folders specified in collection.yml files
      # naturally cannot be expected to live within the `asset_directory`.
      #
      # So, for the build_collection_file! method to correctly consider all
      # generated artifacts, we need to copy the collection files over to the
      # asset_directory.
      #
      # A question you may have: How much does the specific output folder
      # matter, when doing a site generate?  Since the intent is to generate a
      # site, the output folder is not really relevant.  The collection files
      # are copied over to the asset_directory anyway.
      #
      # TODO: parallelize the compilation of collection files?
      #
      #
      # Override each collection file's own `format:` when extensions were
      # requested (CLI or manifest); passed-in options win over the
      # file-extracted ones in Cli::Collection.
      def compile_collections!
        @collection_queue.compact.each { |file| render_collection(file) }
      end

      def render_collection(file)
        render_options = {
          compile: @compile_options,
          output_dir: asset_directory,
          site_generate: true,
        }
        render_options[:format] = @extensions unless @extensions.empty?
        render_options[:changed_since] = @changed_since if @changed_since
        Cli::Collection.render(file.to_s, render_options)
      end
    end
  end
end
