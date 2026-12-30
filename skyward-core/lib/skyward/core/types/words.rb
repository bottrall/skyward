# frozen_string_literal: true

module Skyward::Core::Types::Words
  # @rbs type: Skyward::Core::Types::spec
  # @rbs return: Skyward::Core::Types::Nullable
  def nullable(type)
    Skyward::Core::Types::Nullable.new(type: Skyward::Core::Types.present(Skyward::Core::Types.read(type)))
  end

  # @rbs *values: Symbol | String | Integer
  # @rbs return: Skyward::Core::Types::Enum
  def enum(*values)
    unless !values.empty? && [Symbol, String, Integer].any? { |klass| values.all?(klass) }
      raise ArgumentError,
            'enum takes Symbols, Strings or Integers, all of one kind, such as enum(:low, :high), ' \
            "not #{values.inspect}"
    end

    Skyward::Core::Types::Enum.new(values: values.uniq.freeze)
  end

  # @rbs *types: Skyward::Core::Types::spec
  # @rbs return: Skyward::Core::Types::t
  def any_of(*types)
    raise ArgumentError, 'any_of takes the types a value may have, such as any_of(:string, :integer)' if types.empty?

    Skyward::Core::Types.union(types.map { |type| Skyward::Core::Types.read(type) })
  end
end
