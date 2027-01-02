# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Queries::Named do
  todo = TablesFixtures::Todo
  title = TablesFixtures::TodoTitle

  let(:session) { Skyward::ORM::Connection::Session.new }
  let(:definition) { Skyward::ORM::Query.new(TestDatabase.source(todo), session).select(title).plan }
  let(:named) { Skyward::ORM::Queries::Named.new(:titles, definition, session:) }

  describe '#initialize' do
    it 'refuses a name that is not a Symbol' do
      assert_raises_with_message(ArgumentError, 'A query\'s name must be a Symbol, such as :t, not "titles"') do
        Skyward::ORM::Queries::Named.new('titles', definition, session:)
      end
    end

    it 'is frozen' do
      assert_predicate named, :frozen?
    end

    it "takes its columns from the query's row class" do
      assert_equal %i[id title], named.source.table.schema.columns.keys
    end
  end

  describe '#inspect' do
    it 'names the query' do
      assert_equal 'Query :titles', named.inspect
    end
  end

  describe '#[]' do
    it "refuses a column the row class doesn't have" do
      assert_raises_with_message(ArgumentError, 'Query :titles has no column done.') { named[:done] }
    end

    it 'is an expression for the column, qualified with the name' do
      expected = Skyward::ORM::Queries::Terms::Column.new(
        table: named.source.table, name: :title, qualified: true, alias_name: nil
      )

      assert_equal expected, named[:title].term
    end
  end

  describe '#all' do
    it "is a query of the named one's rows" do
      plan = named.all.plan

      assert_equal [named.source, title], [plan.source, plan.row]
    end
  end
end
