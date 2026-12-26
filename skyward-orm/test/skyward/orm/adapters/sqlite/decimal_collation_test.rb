# frozen_string_literal: true

require 'test_helper'

describe Skyward::ORM::Adapters::SQLite::DecimalCollation do
  collation = Skyward::ORM::Adapters::SQLite::DecimalCollation

  sort = ->(texts) { texts.sort { |left, right| collation.compare(left, right) } }

  describe '.compare' do
    it 'orders numbers by value, not as text' do
      assert_equal %w[-Infinity -10.5 -9.0 0.0 9.0 10.5 1.0e+20 Infinity],
                   sort.call(%w[10.5 Infinity 9.0 -9.0 1.0e+20 0.0 -10.5 -Infinity])
    end

    it 'tells apart numbers a Float would round to the same one' do
      assert_equal(-1, collation.compare('12345678901234567890.123456788', '12345678901234567890.123456789'))
    end

    it 'finds one number written two ways equal' do
      assert_equal 0, collation.compare('1.5', '1.50')
    end

    it "orders text that isn't a number after every number, as text" do
      assert_equal ['Infinity', '', 'NaN', 'abc', "\xFF"], sort.call(["\xFF", 'abc', 'Infinity', 'NaN', ''])
    end
  end
end
