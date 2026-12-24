# frozen_string_literal: true

require "pathname"
require "metanorma/cli/errors"

module Metanorma
  module Cli
    # A compile file list: one document path per line.
    #
    # Blank lines and lines starting with '#' are ignored, and the
    # documents are returned in the order the list declares them, so a
    # caller that shards a corpus keeps its own ordering.
    #
    #   $ cat shard-0.txt
    #   # GM/T 0003.1-2012 (SM2 digital signature)
    #   sources/gmt-0003-1-2012-zh/document.adoc
    #   sources/gmt-0003-1-2012-en/document.adoc
    #   $ metanorma compile -t gb -x html --file-list shard-0.txt
    class FileList
      COMMENT_PREFIX = "#"

      class << self
        # @param path [String] the file list path
        # @return [Array<String>] the listed document paths, in list order
        def read(path)
          new(path).documents
        end
      end

      # @param path [String] the file list path
      def initialize(path)
        @path = Pathname.new(path)
      end

      # @return [Array<String>]
      def documents
        listed = lines.map(&:strip).reject { |line| skip?(line) }
        empty_list! if listed.empty?
        listed
      end

      private

      # @return [Array<String>]
      def lines
        missing_list! unless path.file?
        path.readlines(chomp: true)
      end

      def skip?(line)
        line.empty? || line.start_with?(COMMENT_PREFIX)
      end

      def missing_list!
        raise Errors::FileNotFoundError.new(
          "Specified input file list '#{path}' does not exist",
        )
      end

      def empty_list!
        raise Errors::EmptyFileListError.new(
          "Specified input file list '#{path}' lists no documents",
        )
      end

      attr_reader :path
    end
  end
end
