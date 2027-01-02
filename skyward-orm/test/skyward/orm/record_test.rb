# frozen_string_literal: true

require 'test_helper'
require_relative '../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Record do
  let(:list) { TablesFixtures::List.new(id: 1, name: 'Home') }

  it 'gives every table class the declarations' do
    assert_kind_of Skyward::ORM::Tables::Declarations, Skyward::ORM::Record
  end

  it 'builds rows of no columns until a table class declares some' do
    assert_empty Skyward::ORM::Record.new.to_h
  end

  describe 'querying the connected database' do
    todo = TablesFixtures::Todo

    let(:session) { Skyward::ORM::Connection::SESSION }
    let(:all) { Skyward::ORM::Query.new(TestDatabase.source(TablesFixtures::List), session) }
    let(:milk) do
      todo.new(
        id: 1,
        list_id: 1,
        title: 'Buy milk',
        priority: :normal,
        due_on: nil,
        done: false,
        created_at: Time.utc(2026, 10, 18, 9, 30)
      )
    end

    let(:empty) { TestDatabase.empty }
    let(:connection) do
      types = empty.adapter
      done, created_at = [false, milk.created_at].map do |value|
        Skyward::ORM::Migrations::Definitions.literal(types.encode(value))
      end
      empty.connect.tap do |connection|
        integer = types.sql_type(TestDatabase.column(:integer))
        connection.execute("CREATE TABLE lists (id #{integer} PRIMARY KEY, name TEXT)")
        connection.execute(
          "CREATE TABLE todos (id #{empty.primary_key}, " \
          "list_id #{integer} NOT NULL CONSTRAINT todos_list_id_fkey REFERENCES lists, " \
          'title TEXT NOT NULL CONSTRAINT todos_title_key UNIQUE ' \
          'CONSTRAINT todos_title_check CHECK (length(title) BETWEEN 1 AND 200), ' \
          "priority TEXT NOT NULL DEFAULT 'normal', due_on #{types.sql_type(TestDatabase.column(:date))}, " \
          "done #{types.sql_type(TestDatabase.column(:boolean))} NOT NULL DEFAULT #{done}, " \
          "created_at #{types.sql_type(TestDatabase.column(:time))} NOT NULL DEFAULT #{created_at})"
        )
        connection.execute("INSERT INTO lists VALUES (1, 'Home')")
      end
    end

    before do
      session.connect(
        Skyward::ORM::Database.new(
          empty.adapter,
          Skyward::ORM::Connection::Pool.new(1, -> { connection }),
          empty.adapter.tables(connection),
          check: false
        )
      )
    end

    describe '.[]' do
      it 'is an expression for the column' do
        assert_equal(
          Skyward::ORM::Queries::Terms::Column.new(table: todo, name: :title, qualified: true, alias_name: nil),
          todo[:title].term
        )
      end
    end

    describe '.all' do
      it 'is a query of every row' do
        assert_equal all.to_sql, TablesFixtures::List.all.to_sql
      end

      it 'asks for every row, so it can change them all' do
        assert_equal 1, TablesFixtures::List.all.update(name: 'Work').run
      end
    end

    describe '.join' do
      it 'starts from every row' do
        assert_equal all.join(TablesFixtures::Todo, id: :list_id).to_sql,
                     TablesFixtures::List.join(TablesFixtures::Todo, id: :list_id).to_sql
      end

      it 'passes a condition on' do
        assert_equal all.join(TablesFixtures::Todo, 'todos.list_id = ?', 1).to_sql,
                     TablesFixtures::List.join(TablesFixtures::Todo, 'todos.list_id = ?', 1).to_sql
      end
    end

    describe '.left_join' do
      it 'starts from every row' do
        assert_equal all.left_join(TablesFixtures::Todo, id: :list_id).to_sql,
                     TablesFixtures::List.left_join(TablesFixtures::Todo, id: :list_id).to_sql
      end

      it 'passes a condition on' do
        assert_equal all.left_join(TablesFixtures::Todo, 'todos.list_id = ?', 1).to_sql,
                     TablesFixtures::List.left_join(TablesFixtures::Todo, 'todos.list_id = ?', 1).to_sql
      end
    end

    describe '.cross_join' do
      it 'starts from every row' do
        assert_equal all.cross_join(TablesFixtures::Todo).to_sql,
                     TablesFixtures::List.cross_join(TablesFixtures::Todo).to_sql
      end
    end

    describe '.where' do
      it 'starts from every row' do
        assert_equal all.where(name: 'Work').to_sql, TablesFixtures::List.where(name: 'Work').to_sql
      end

      it 'passes SQL on' do
        assert_equal all.where('name = ?', 'Work').to_sql, TablesFixtures::List.where('name = ?', 'Work').to_sql
      end
    end

    describe '.exclude' do
      it 'starts from every row' do
        assert_equal all.exclude(name: 'Work').to_sql, TablesFixtures::List.exclude(name: 'Work').to_sql
      end
    end

    describe '.order' do
      it 'starts from every row' do
        assert_equal all.order(name: :desc).to_sql, TablesFixtures::List.order(name: :desc).to_sql
      end
    end

    describe '.with' do
      it 'starts from all rows, declaring the named query' do
        titles = todo.select(TablesFixtures::TodoTitle).as(:titles)

        assert_equal todo.all.with(titles).to_sql, todo.with(titles).to_sql
      end
    end

    describe '.find_by' do
      it 'starts from every row' do
        connection.execute("INSERT INTO lists VALUES (2, 'Work')")

        assert_equal all.where(name: 'Work').first, TablesFixtures::List.find_by(name: 'Work')
      end
    end

    describe '.select' do
      title = TablesFixtures::TodoTitle

      it 'starts from every row' do
        assert_equal Skyward::ORM::Query.new(TestDatabase.source(todo), session).select(title).to_sql,
                     todo.select(title).to_sql
      end

      it 'passes expressions on' do
        all = Skyward::ORM::Query.new(TestDatabase.source(todo), session)

        assert_equal all.select(title, title: 'upper(title)').to_sql, todo.select(title, title: 'upper(title)').to_sql
      end
    end

    describe '.insert' do
      it 'inserts a row, returning how many rows it inserted' do
        inserted = todo.insert(list_id: 1, title: 'Buy milk').run

        assert_equal [1, [milk]], [inserted, todo.all.run]
      end
    end

    describe '.insert_all' do
      it 'inserts the rows, returning how many it inserted' do
        assert_equal 2, todo.insert_all([{ list_id: 1, title: 'Buy milk' }, { list_id: 1, title: 'Buy eggs' }]).run
      end
    end

    describe '.update_each' do
      it 'updates the rows, returning how many it changed' do
        todo.insert(list_id: 1, title: 'Buy milk').run

        assert_equal 1, todo.update_each([{ id: 1, title: 'Buy eggs' }]).run
      end
    end
  end

  describe '#initialize' do
    it 'sets the columns' do
      assert_equal({ id: 1, name: 'Home' }, list.to_h)
    end

    it 'freezes the row' do
      assert_predicate list, :frozen?
    end
  end

  describe '#with' do
    it 'returns a copy with the changes' do
      assert_equal TablesFixtures::List.new(id: 1, name: 'Work'), list.with(name: 'Work')
    end

    it 'leaves the row as it was' do
      list.with(name: 'Work')

      assert_equal 'Home', list.name
    end
  end
end
