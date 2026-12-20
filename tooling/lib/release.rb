# frozen_string_literal: true

module Release
  extend self

  VERSION_FILES = %w[
    skyward-core/lib/skyward/core/version.rb
    skyward-api/lib/skyward/api/version.rb
    skyward-orm/lib/skyward/orm/version.rb
    skyward/lib/skyward/version.rb
  ].freeze

  ASSIGNMENT = /VERSION = (['"])(.*?)\1/

  # @rbs source: String
  # @rbs return: String?
  def version(source) = source[ASSIGNMENT, 2]

  # @rbs sources: Array[String]
  # @rbs return: String?
  def shared(sources)
    versions = sources.map { |source| version(source) }.uniq
    versions.first if versions.size == 1
  end
end
