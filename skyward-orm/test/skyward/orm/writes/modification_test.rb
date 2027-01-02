# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Writes::Modification do
  list = TablesFixtures::List
  duplicate = "UPDATE lists SET name = 'Home'"

  let(:empty) { TestDatabase.empty }
  let(:connection) do
    empty.connect.tap do |connection|
      connection.execute("CREATE TABLE lists (id #{empty.primary_key}, name TEXT CONSTRAINT lists_name_key UNIQUE)")
      connection.execute("INSERT INTO lists (name) VALUES ('Home'), ('Work')")
    end
  end
  let(:sent) { [] }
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
  let(:deletion) { modification('DELETE FROM lists WHERE id = 2') }
  let(:violation) do
    connection
    empty.violated(
      Skyward::ORM::Violation.new(kind: :unique, constraint: 'lists_name_key', columns: [:name], message: nil),
      duplicate,
      :lists
    )
  end

  def modification(sql, empty: false)
    statement = lambda do |_database, returned_row|
      [[sql, (Skyward::ORM::Statements.returning(returned_row) if returned_row)].compact.join(' '), []]
    end
    Skyward::ORM::Writes::Modification.new(TablesFixtures::List, session, statement, empty:)
  end

  describe '#returning' do
    it "refuses a row class with a field the table doesn't have" do
      assert_raises(ArgumentError) { deletion.returning(TablesFixtures::OpenCount) }
    end

    it 'runs nothing until run' do
      deletion.returning(list)

      assert_empty sent
    end

    it 'returns no rows for an empty write, without running its statement' do
      returned = modification('DELETE FROM lists', empty: true).returning(list).run

      assert_equal [[], []], [returned, sent]
    end

    it 'returns the violation the statement causes' do
      assert_equal violation, modification(duplicate).returning(list).run
    end

    it 'returns the rows the statement returns, as the row class it was given' do
      assert_equal [list.new(id: 2, name: 'Work')], deletion.returning(list).run
    end

    it 'returns rows of its table class when given no row class' do
      assert_equal [list.new(id: 2, name: 'Work')], deletion.returning.run
    end

    it 'returns no rows when the statement changes none' do
      assert_empty modification('DELETE FROM lists WHERE id = 3').returning(list).run
    end
  end

  describe '#run' do
    it 'returns 0 for an empty write, without running its statement' do
      changed = modification('DELETE FROM lists', empty: true).run

      assert_equal [0, []], [changed, sent]
    end

    it 'returns the violation the statement causes' do
      assert_equal violation, modification(duplicate).run
    end

    it 'returns how many rows the statement changed' do
      assert_equal 1, deletion.run
    end
  end

  describe '#run!' do
    it 'raises the violation run returns' do
      assert_raises_with_violation(violation) { modification(duplicate).run! }
    end

    it 'returns how many rows the statement changed' do
      assert_equal 1, deletion.run!
    end
  end
end
