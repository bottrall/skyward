# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Queries::Derived do
  row = TablesFixtures::TodoTitle

  let(:derived) { Skyward::ORM::Queries::Derived.new(:titles, row) }

  describe '#initialize' do
    it "has the row class's fields as its columns, under its name" do
      assert_equal [:titles, %i[id title], %i[integer string]],
                   [derived.schema.table, derived.schema.columns.keys, derived.schema.columns.values.map(&:type)]
    end

    it 'is frozen' do
      assert_predicate derived, :frozen?
    end
  end

  describe '#to_s' do
    it 'names the query' do
      assert_equal 'Query :titles', derived.to_s
    end
  end

  describe '#==' do
    it 'needs the same name and row class' do
      others = [
        Skyward::ORM::Queries::Derived.new(:titles, row),
        Skyward::ORM::Queries::Derived.new(:others, row),
        Skyward::ORM::Queries::Derived.new(:titles, TablesFixtures::TodoId),
        :titles
      ]

      assert_equal([true, false, false, false], others.map { |other| derived == other })
    end
  end

  describe '#eql?' do
    it 'finds an equal one as a Hash key, which the SQL and decoder caches rely on' do
      assert_equal 1, { derived => 1 }[Skyward::ORM::Queries::Derived.new(:titles, row)]
    end
  end
end
