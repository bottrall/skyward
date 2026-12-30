# frozen_string_literal: true

class Skyward::Core::Signatures::Declarers
  # @rbs @declarers: Array[^() -> Array[Skyward::Core::Signatures::Declaration]]

  # @rbs return: void
  def initialize
    @declarers = []
  end

  # @rbs declarer: ^() -> Array[Skyward::Core::Signatures::Declaration]
  # @rbs return: void
  def add(declarer)
    @declarers = [*@declarers, declarer]
  end

  # @rbs return: Array[Skyward::Core::Signatures::Declaration]
  def declarations = @declarers.flat_map(&:call)
end
