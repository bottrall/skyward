# frozen_string_literal: true

require 'test_helper'

describe Skyward::ORM::Adapters::SQLite::DecimalSum do
  def sum(*values)
    total = Skyward::ORM::Adapters::SQLite::DecimalSum.new
    values.each { |value| total.step(value) }
    total.finalize
  end

  describe '#step' do
    it 'refuses a Float' do
      message = "decimal_sum adds exact decimals, not 0.1 (Float). SQLite's arithmetic on a BigDecimal column " \
                'returns a Float, so sum the column itself.'

      assert_raises_with_message(ArgumentError, message) { sum(0.1) }
    end

    it 'skips NULL' do
      assert_equal '1.5', sum(nil, '1.5', nil)
    end

    it "refuses text that isn't a number" do
      assert_raises(ArgumentError) { sum('abc') }
    end

    it 'adds text and Integers with every digit' do
      assert_equal '12345678901234567893.423456789', sum('12345678901234567890.123456789', '0.1', '0.2', 3)
    end
  end

  describe '#finalize' do
    it 'is NULL when there was nothing to add, as sum is' do
      assert_nil sum
    end

    it 'writes the total as a column stores it, without an exponent' do
      assert_equal '100000000000000000000.0', sum('1.0e+20')
    end
  end
end
