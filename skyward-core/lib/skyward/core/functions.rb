# frozen_string_literal: true

module Skyward::Core::Functions
  # @rbs &: (Skyward::Core::Types::DataBuilder) [self: Skyward::Core::Types::DataBuilder] -> void
  # @rbs return: untyped
  def data(&)
    raise ArgumentError, 'Skyward.data takes a block that defines its fields' unless block_given?

    builder = Skyward::Core::Types::DataBuilder.new
    builder.instance_eval(&)
    raise ArgumentError, 'Skyward.data needs at least one field' if builder.fields.empty?

    Skyward::Core::Types::DataClass.define(builder.fields)
  end
end
