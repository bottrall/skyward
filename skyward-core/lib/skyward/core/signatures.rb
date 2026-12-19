# frozen_string_literal: true

module Skyward::Core::Signatures
  extend self

  LOADER = Loader.new #: Loader

  # @rbs path: String
  # @rbs return: void
  def register(path) = LOADER.register(path)

  # @rbs directory: String
  # @rbs return: RBS::DefinitionBuilder
  def load(directory) = LOADER.load(directory)
end
