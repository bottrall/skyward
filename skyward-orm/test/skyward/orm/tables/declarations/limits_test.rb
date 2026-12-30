# frozen_string_literal: true

require 'test_helper'

describe Skyward::ORM::Tables::Declarations::Limits do
  def rules(type, **limits)
    field = Skyward::Core::Types::Fields.build(:value, type, description: 'A value.', **limits)
    Skyward::ORM::Tables::Declarations::Limits.checks(field).map { |check| [check.column, check.rule.expression] }
  end

  describe '.checks' do
    it 'is empty for a field with no limits' do
      assert_empty rules(:string)
    end

    it 'has no upper bound for a range with no end' do
      assert_equal [[:value, 'length("value") >= 1']], rules(:string, length: (1..))
    end

    it 'has no lower bound for a range with no beginning' do
      assert_equal [[:value, 'length("value") <= 199']], rules(:string, length: ...200)
    end

    it "checks a string's length between two bounds" do
      assert_equal [[:value, 'length("value") BETWEEN 1 AND 200']], rules(:string, length: 1..200)
    end

    it "checks a number's value" do
      assert_equal [[:value, '"value" BETWEEN -5 AND 5']], rules(:integer, range: -5..5)
    end
  end
end
