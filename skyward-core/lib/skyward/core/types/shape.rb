# frozen_string_literal: true

module Skyward::Core::Types::Shape
  # @rbs @fields: Array[Skyward::Core::Types::Field]?

  # @rbs return: Array[Skyward::Core::Types::Field]
  def fields = @fields || []

  private

  # @rbs added: Array[Skyward::Core::Types::Field]
  # @rbs return: void
  def add_fields(added)
    @fields = Skyward::Core::Types::Fields.joined(fields, added)
  end
end
