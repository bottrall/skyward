# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Queries::Raw do
  overdue = TablesFixtures::Overdue
  named = 'SELECT name FROM lists WHERE name = ?'
  late = "SELECT ? AS days_late, name AS title FROM lists WHERE name = 'Home'"

  let(:empty) { TestDatabase.empty }
  let(:connection) do
    empty.connect.tap do |connection|
      connection.execute("CREATE TABLE lists (id #{empty.primary_key}, name TEXT)")
      connection.execute("INSERT INTO lists (name) VALUES ('Home'), ('Work')")
    end
  end
  let(:sent) { [] }
  let(:query) { Skyward::ORM::Queries::Raw.new(nil, named, ['Home'], session:) }
  let(:session) do
    Skyward::ORM::Connection::Session.new.tap do |session|
      session.connect(
        Skyward::ORM::Database.new(
          empty.adapter,
          Skyward::ORM::Connection::Pool.new(1, -> { TestDatabase::Recording.new(connection:, sent:) }),
          empty.adapter.tables(connection),
          check: false
        )
      )
    end
  end

  describe '.from' do
    it 'refuses anything but a row class or the SQL first, which untyped code can pass' do
      assert_raises_with_message(ArgumentError, 'Skyward.query takes a row class or the SQL as its first argument') do
        Skyward::ORM::Queries::Raw.from(:lists, 'SELECT 1')
      end
    end

    it 'returns symbol-keyed hashes when the SQL comes first' do
      assert_equal [{ name: 'Home' }], Skyward::ORM::Queries::Raw.from(named, 'Home', session:).run
    end

    it 'returns rows of the row class that comes first, from the SQL after it' do
      assert_equal [overdue.new(title: 'Home', days_late: 3)],
                   Skyward::ORM::Queries::Raw.from(overdue, late, 3, session:).run
    end
  end

  describe '#initialize' do
    it 'is frozen' do
      assert_predicate query, :frozen?
    end

    it 'runs nothing until run' do
      query

      assert_empty sent
    end
  end

  describe '#run' do
    it 'runs the SQL again on each call' do
      2.times { query.run }

      assert_equal 2, sent.size
    end
  end
end
