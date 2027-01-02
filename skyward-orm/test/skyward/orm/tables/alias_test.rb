# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Tables::Alias do
  todo = TablesFixtures::Todo
  let(:empty) { TestDatabase.empty }

  let(:connection) do
    types = empty.adapter
    integer, date, bool, time = %i[integer date boolean time].map { |type| types.sql_type(TestDatabase.column(type)) }
    empty.connect.tap do |connection|
      connection.execute("CREATE TABLE lists (id #{integer} PRIMARY KEY, name TEXT)")
      connection.execute(
        "CREATE TABLE todos (id #{integer} PRIMARY KEY, list_id #{integer}, title TEXT, priority TEXT, " \
        "due_on #{date}, done #{bool}, created_at #{time})"
      )
      connection.execute("INSERT INTO lists VALUES (1, 'Home')")
      connection.execute(
        "INSERT INTO todos VALUES (1, 1, 'Buy milk', 'normal', NULL, #{types.encode(false)}, '2026-10-18 09:30:00')"
      )
    end
  end

  let(:session) do
    Skyward::ORM::Connection::Session.new.tap do |session|
      session.connect(
        Skyward::ORM::Database.new(
          empty.adapter,
          Skyward::ORM::Connection::Pool.new(1, -> { connection }),
          empty.adapter.tables(connection),
          check: false
        )
      )
    end
  end

  let(:alias_ref) { Skyward::ORM::Tables::Alias.new(todo, :t, session:) }

  describe '#initialize' do
    it 'refuses a name that is not a Symbol' do
      assert_raises_with_message(ArgumentError, 'A table alias must be a Symbol, such as :t, not "t"') do
        Skyward::ORM::Tables::Alias.new(todo, 't', session:)
      end
    end

    it 'is frozen' do
      assert_predicate alias_ref, :frozen?
    end
  end

  describe '#inspect' do
    it 'names the table and its alias' do
      assert_equal 'TablesFixtures::Todo as :t', alias_ref.inspect
    end
  end

  describe '#[]' do
    it 'is an expression for the column, qualified with the alias' do
      assert_equal Skyward::ORM::Queries::Terms::Column.new(table: todo, name: :title, qualified: true, alias_name: :t),
                   alias_ref[:title].term
    end
  end

  describe '#source' do
    it 'is the table under its alias' do
      assert_equal TestDatabase.source(todo, alias_name: :t), alias_ref.source
    end
  end

  describe '#all' do
    it 'is a query of every row, from the aliased table' do
      sql = 'SELECT "id", "list_id", "title", "priority", "due_on", "done", "created_at" FROM "todos" AS "t"'

      assert_equal [sql, []], alias_ref.all.to_sql
    end
  end

  describe 'query clauses' do
    it 'starts from all rows of the aliased table' do
      assert_equal alias_ref.all.where(done: false).to_sql, alias_ref.where(done: false).to_sql
    end
  end
end
