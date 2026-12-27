# frozen_string_literal: true

# @rbs generic out T
class Skyward::API::Responses::Events
  # @dynamic headers
  attr_reader :headers #: Skyward::API::headers

  # @dynamic block
  attr_reader :block #: ^(Skyward::API::EventStream[T]) -> void

  # @rbs headers: Skyward::API::headers
  # @rbs block: ^(Skyward::API::EventStream[T]) -> void
  # @rbs return: void
  def initialize(headers:, block:)
    @headers = headers
    @block = block
    freeze
  end
end
