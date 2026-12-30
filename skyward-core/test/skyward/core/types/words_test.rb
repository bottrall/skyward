# frozen_string_literal: true

require 'test_helper'

describe Skyward::Core::Types::Words do
  types = Skyward::Core::Types
  let(:words) { Object.new.extend(Skyward::Core::Types::Words) }

  describe '#nullable' do
    it 'reads the type inside' do
      assert_equal types::Nullable.new(type: types.read([:string])), words.nullable([:string])
    end

    it 'is the same type when it is nullable already' do
      assert_equal words.nullable(:string), words.nullable(words.nullable(:string))
    end
  end

  describe '#enum' do
    it 'refuses no values, a mix, and values that are not Symbols, Strings or Integers' do
      { [] => '[]', [:low, 'high'] => '[:low, "high"]', [1.5, 2.5] => '[1.5, 2.5]' }.each do |values, written|
        assert_raises_with_message(
          ArgumentError,
          "enum takes Symbols, Strings or Integers, all of one kind, such as enum(:low, :high), not #{written}"
        ) { words.enum(*values) }
      end
    end

    it 'keeps each value once' do
      assert_equal types::Enum.new(values: %w[low high]), words.enum('low', 'high', 'low')
    end

    it 'takes Integers' do
      assert_equal types::Enum.new(values: [12, 24]), words.enum(12, 24)
    end
  end

  describe '#any_of' do
    it 'refuses no types' do
      assert_raises_with_message(
        ArgumentError,
        'any_of takes the types a value may have, such as any_of(:string, :integer)'
      ) { words.any_of }
    end

    it 'is a union of the types' do
      assert_equal types::Union.new(types: [types.read(:string), types.read([:integer])]),
                   words.any_of(:string, [:integer])
    end
  end
end
