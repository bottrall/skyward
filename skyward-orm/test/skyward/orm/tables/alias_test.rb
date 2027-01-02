# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Tables::Alias do
  todo = TablesFixtures::Todo
  list = TablesFixtures::List
  title = TablesFixtures::TodoTitle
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

  describe '#all' do
    it 'is a query of every row, from the aliased table' do
      sql = 'SELECT "id", "list_id", "title", "priority", "due_on", "done", "created_at" FROM "todos" AS "t"'

      assert_equal [sql, []], alias_ref.all.to_sql
    end
  end

  describe 'query clauses' do
    it 'starts from all rows, as a table class does' do
      all = alias_ref.all
      queries = [
        all.where(done: false), all.exclude(done: false), all.order(:title), all.select(title),
        all.join(list, list_id: :id), all.left_join(list, list_id: :id)
      ]

      assert_equal queries.map(&:to_sql),
                   [
                     alias_ref.where(done: false).to_sql, alias_ref.exclude(done: false).to_sql,
                     alias_ref.order(:title).to_sql, alias_ref.select(title).to_sql,
                     alias_ref.join(list, list_id: :id).to_sql, alias_ref.left_join(list, list_id: :id).to_sql
                   ]
    end

    it 'finds a row' do
      expected = todo.new(
        id: 1,
        list_id: 1,
        title: 'Buy milk',
        priority: :normal,
        due_on: nil,
        done: false,
        created_at: Time.utc(2026, 10, 18, 9, 30)
      )

      assert_equal expected, alias_ref.find_by(done: false)
    end
  end
end
