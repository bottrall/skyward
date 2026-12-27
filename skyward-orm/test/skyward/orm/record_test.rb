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
    reader = Skyward::Core::Types::Reader.new(
      Skyward::Core::Signatures.load(File.expand_path('../../fixtures/tables/sig', __dir__)),
      refinements: Skyward::ORM::Tables::ColumnTypes::REFINEMENTS
    )
    todo = TablesFixtures::Todo

    let(:session) { Skyward::ORM::Connection::SESSION }
    let(:all) { Skyward::ORM::Query.new(TablesFixtures::List, session) }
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
          "done #{types.sql_type(TestDatabase.column(:bool))} NOT NULL DEFAULT #{done}, " \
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
          Skyward::ORM::Tables::ColumnTypes.new(reader),
          empty.adapter.tables(connection),
          check: false
        )
      )
    end

    describe '.all' do
      it 'is a query of every row' do
        assert_equal all.to_sql, TablesFixtures::List.all.to_sql
      end

      it 'asks for every row, so it can change them all' do
        assert_equal 1, TablesFixtures::List.all.update(name: 'Work')
      end
    end

    describe '.join' do
      it 'starts from every row' do
        assert_equal all.join(TablesFixtures::Todo, id: :list_id).to_sql,
                     TablesFixtures::List.join(TablesFixtures::Todo, id: :list_id).to_sql
      end
    end

    describe '.left_join' do
      it 'starts from every row' do
        assert_equal all.left_join(TablesFixtures::Todo, id: :list_id).to_sql,
                     TablesFixtures::List.left_join(TablesFixtures::Todo, id: :list_id).to_sql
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

    describe '.find_by' do
      it 'starts from every row' do
        connection.execute("INSERT INTO lists VALUES (2, 'Work')")

        assert_equal all.where(name: 'Work').first, TablesFixtures::List.find_by(name: 'Work')
      end
    end

    describe '.into' do
      title = TablesFixtures::TodoTitle

      it 'starts from every row' do
        assert_equal Skyward::ORM::Query.new(todo, session).into(title).to_sql, todo.into(title).to_sql
      end

      it 'passes expressions on' do
        assert_equal Skyward::ORM::Query.new(todo, session).into(title, title: 'upper(title)').to_sql,
                     todo.into(title, title: 'upper(title)').to_sql
      end

      it 'starts a query that can insert' do
        assert_equal title.new(id: 1, title: 'Buy milk'), todo.into(title).insert(list_id: 1, title: 'Buy milk')
      end

      describe "isn't an explicit all, so" do
        def every_row(method)
          "TablesFixtures::Todo can't #{method} a query with no conditions, which would change every row. " \
            'Narrow it with where or exclude, or start from TablesFixtures::Todo.all to change every row.'
        end

        it "can't update every row" do
          assert_raises_with_message(ArgumentError, every_row('update')) { todo.into(title).update(done: true) }
        end

        it "can't delete every row" do
          assert_raises_with_message(ArgumentError, every_row('delete')) { todo.into(title).delete }
        end
      end
    end

    describe '.insert' do
      it 'inserts a row, returning how many rows it inserted' do
        inserted = todo.insert(list_id: 1, title: 'Buy milk')

        assert_equal [1, [milk]], [inserted, todo.all.to_a]
      end
    end

    describe '.insert!' do
      it 'raises the violation insert returns' do
        assert_raises(Skyward::ORM::ViolationError) { todo.insert!(list_id: 9, title: 'Buy milk') }
      end
    end

    describe '.insert_all' do
      it 'inserts the rows, returning how many it inserted' do
        assert_equal 2, todo.insert_all([{ list_id: 1, title: 'Buy milk' }, { list_id: 1, title: 'Buy eggs' }])
      end
    end

    describe '.insert_all!' do
      it 'raises the violation insert_all returns' do
        assert_raises(Skyward::ORM::ViolationError) { todo.insert_all!([{ list_id: 9, title: 'Buy milk' }]) }
      end
    end

    describe '.on_conflict_do_nothing' do
      it 'inserts a row unless it conflicts, returning how many rows it inserted' do
        upsert = todo.on_conflict_do_nothing(:title)

        assert_equal [1, 0, 1], [*Array.new(2) { upsert.insert(list_id: 1, title: 'Buy milk') }, todo.all.count]
      end
    end

    describe '.on_conflict_do_update' do
      it 'inserts a row, or updates the one it conflicts with' do
        upsert = todo.on_conflict_do_update(:title, set: [:done])
        written = [false, true].map { |done| upsert.insert(list_id: 1, title: 'Buy milk', done:) }

        assert_equal [[1, 1], [milk.with(done: true)]], [written, todo.all.to_a]
      end
    end
  end

  describe '.members' do
    it 'is the columns, in order' do
      assert_equal %i[id name], TablesFixtures::List.members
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
