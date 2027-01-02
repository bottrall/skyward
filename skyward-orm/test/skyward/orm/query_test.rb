# frozen_string_literal: true

require 'test_helper'
require_relative '../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Query do
  todo = TablesFixtures::Todo
  list = TablesFixtures::List
  title = TablesFixtures::TodoTitle

  violation = Skyward::ORM::Violation.new(
    kind: :foreign_key, constraint: 'todos_list_id_fkey', columns: [:list_id], message: nil
  )

  let(:empty) { TestDatabase.empty }
  let(:adapter) { empty.adapter }
  let(:numbered) { empty.numbered }
  let(:check) { false }
  let(:connection) do
    types = empty.adapter
    integer, date, bool, time = %i[integer date boolean time].map { |type| types.sql_type(TestDatabase.column(type)) }
    empty.connect.tap do |connection|
      connection.execute("CREATE TABLE lists (id #{integer} PRIMARY KEY, name TEXT CONSTRAINT lists_name_key UNIQUE)")
      connection.execute("INSERT INTO lists VALUES (1, 'Home'), (2, 'Work')")
      connection.execute(
        "CREATE TABLE todos (id #{integer} PRIMARY KEY, " \
        "list_id #{integer} CONSTRAINT todos_list_id_fkey REFERENCES lists ON DELETE RESTRICT, " \
        'title TEXT NOT NULL CONSTRAINT todos_title_check CHECK (length(title) BETWEEN 1 AND 200), ' \
        "priority TEXT, due_on #{date}, done #{bool}, created_at #{time})"
      )
      connection.execute(
        "CREATE TABLE searches (id #{integer} PRIMARY KEY, title TEXT NOT NULL, " \
        'search TEXT NOT NULL GENERATED ALWAYS AS (lower(title)) STORED)'
      )
    end
  end
  let(:sent) { [] }
  let(:session) do
    Skyward::ORM::Connection::Session.new.tap do |session|
      session.connect(
        Skyward::ORM::Database.new(
          adapter,
          Skyward::ORM::Connection::Pool.new(1, -> { TestDatabase::Recording.new(connection:, sent:) }),
          empty.adapter.tables(connection),
          check:
        )
      )
    end
  end
  let(:query) { Skyward::ORM::Query.new(TestDatabase.source(todo), session) }
  let(:later_alias) { Skyward::ORM::Tables::Alias.new(todo, :later, session:) }
  let(:home_query) { Skyward::ORM::Query.new(TestDatabase.source(list), session).where(name: 'Home').select(TablesFixtures::ListId) }
  let(:notes) do
    Class.new(Skyward::ORM::Record) do
      table :notes
      field :id, :untyped, description: 'The id.'
    end
  end
  let(:milk) do
    todo.new(
      id: 1,
      list_id: nil,
      title: 'Buy milk',
      priority: :high,
      due_on: nil,
      done: false,
      created_at: Time.utc(2026, 10, 18, 9, 30)
    )
  end
  let(:eggs) { milk.with(id: 2, title: 'Buy eggs', priority: :normal, due_on: Date.new(2026, 10, 20), done: true) }

  def insert(*rows)
    rows.each do |row|
      placeholders = Array.new(row.to_h.size) { |index| adapter.placeholder(index + 1) }
      connection.execute(
        %(INSERT INTO "#{row.class.table_name}" VALUES (#{placeholders.join(', ')})),
        row.to_h.values.map { |value| adapter.encode(value) }
      )
    end
  end

  def create_arrays
    columns = %i[integer float decimal string boolean date time].map do |element|
      "#{element.to_s.sub('boolean', 'bool')}s #{adapter.sql_type(TestDatabase.column(:array, element:))}"
    end
    strings = adapter.sql_type(TestDatabase.column(:array, element: :string))
    connection.execute(
      "CREATE TABLE arrays (id #{adapter.sql_type(TestDatabase.column(:integer))}, #{columns.join(', ')}, " \
      "weekdays #{strings}, tags #{strings})"
    )
    connection.execute('INSERT INTO arrays (id) VALUES (1)')
  end

  def traced
    yield
    sent
  end

  describe '#update' do
    let(:named) { query.select(TablesFixtures::TodoTitle).as(:titles) }

    before { insert(milk, eggs) }

    it 'refuses no values' do
      assert_raises_with_message(
        ArgumentError,
        'TablesFixtures::Todo update needs a column to set, such as update(done: true)'
      ) do
        query.where(id: 1).update
      end
    end

    it 'refuses a named query' do
      assert_raises_with_message(
        ArgumentError,
        "Query :titles can't update: a named query is only read. Write through its table class"
      ) do
        named.all.update(title: 'x')
      end
    end

    it 'refuses a with or distinct, naming each' do
      expected = "TablesFixtures::Todo can't update a query with with or distinct, " \
                 "which PostgreSQL and SQLite don't both support"

      assert_raises_with_message(ArgumentError, expected) do
        query.with(named).distinct.where(id: 1).update(done: true)
      end
    end

    it "refuses an order, which PostgreSQL and SQLite don't both support" do
      expected = "TablesFixtures::Todo can't update a query with order, which PostgreSQL and SQLite don't both support"

      assert_raises_with_message(ArgumentError, expected) { query.where(id: 1).order(:title).update(done: true) }
    end

    it 'refuses a join, order, group, having, limit or offset, naming each' do
      expected = "TablesFixtures::Todo can't update a query with join, order, group, having, limit or offset, " \
                 "which PostgreSQL and SQLite don't both support"

      assert_raises_with_message(ArgumentError, expected) do
        query.join(list, list_id: :id).where(id: 1).order(:title).group(:done).having(done: false)
             .limit(1).offset(1).update(done: true)
      end
    end

    it 'refuses a query with no conditions, which would change every row' do
      expected = "TablesFixtures::Todo can't update a query with no conditions, which would change every row. " \
                 'Narrow it with where or exclude, or start from TablesFixtures::Todo.all to change every row.'

      assert_raises_with_message(ArgumentError, expected) { query.where.update(done: true) }
    end

    it "refuses a column the table doesn't have" do
      assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo has no column dnoe. Did you mean done?') do
        query.where(id: 1).update(dnoe: true).run
      end
    end

    it "refuses a value its column's type doesn't take" do
      assert_raises_with_message(ArgumentError, %(TablesFixtures::Todo.done is bool, not "yes" (String))) do
        query.where(id: 1).update(done: 'yes').run
      end
    end

    it 'sets the values on the rows that match, and returns how many it changed' do
      updated = query.where(id: 2).update(title: 'Buy bread', done: false).run

      assert_equal [1, [milk, eggs.with(title: 'Buy bread', done: false)]], [updated, query.order(:id).run]
    end

    it 'runs nothing until run' do
      assert_empty(traced { query.where(id: 1).update(done: true) })
    end

    it 'runs one UPDATE, returning nothing' do
      assert_equal(
        [empty.shown(%(UPDATE "todos" SET "done" = ? WHERE "id" = ?), [true, 1])],
        traced { query.where(id: 1).update(done: true).run }
      )
    end

    it 'renders its SQL once for each shape' do
      query.where(id: 1).update(done: true).run
      query.where(id: 2).update(done: false).run

      assert_same sent.dig(0, 0), sent.dig(1, 0)
    end

    it 'returns every column of the table class' do
      query.where(id: 1).update(title: 'Buy bread').returning(todo).run
      returned = %(RETURNING "id", "list_id", "title", "priority", "due_on", "done", "created_at")

      assert_equal empty.shown(%(UPDATE "todos" SET "title" = ? WHERE "id" = ? #{returned}), ['Buy bread', 1]),
                   sent.last
    end

    it 'renders its SQL apart for each row class it returns, and for none' do
      updating = query.where(id: 1).update(title: 'Buy bread')
      updating.run
      updating.returning(todo).run
      updating.returning(title).run
      shown = empty.shown(%(UPDATE "todos" SET "title" = ? WHERE "id" = ? RETURNING "id", "title"), ['Buy bread', 1])

      assert_equal shown, sent.last
    end

    it 'renders its SQL apart for each set of columns' do
      query.where(id: 1).update(done: true).run
      query.where(id: 1).update(title: 'Buy bread').run

      assert_equal empty.shown(%(UPDATE "todos" SET "title" = ? WHERE "id" = ?), ['Buy bread', 1]), sent.last
    end

    it 'updates the rows of an aliased query' do
      sql = %(UPDATE "todos" AS "later" SET "done" = ? WHERE "later"."id" = ?)
      updated = later_alias.where(later_alias[:id].eq(1)).update(done: true).run
      statement = sent.last

      assert_equal [empty.shown(sql, [true, 1]), 1, true], [statement, updated, query.find_by(id: 1).done]
    end

    it 'updates the rows whose column a query selects' do
      sql = %(UPDATE "todos" SET "done" = ? WHERE "list_id" IN (SELECT "id" FROM "lists" WHERE "name" = ?))
      insert(milk.with(id: 3, list_id: 1), milk.with(id: 4, title: 'Buy bread', list_id: 2))
      updated = query.where(list_id: home_query).update(done: true).run
      statement = sent.last

      assert_equal [empty.shown(sql, [true, 'Home']), 1, true], [statement, updated, query.find_by(id: 3).done]
    end

    describe 'with numbered placeholders' do
      let(:adapter) { numbered }

      it "numbers a grouped subquery's placeholders after the values it sets" do
        prefix = Skyward.fragment('coalesce(?, ?)', todo[:title], '-')
        grouped = query.group(prefix).having(prefix.eq('Buy milk')).select(TablesFixtures::TodoId, id: todo[:id].max)

        assert_equal 1, query.where(id: grouped).update(title: 'Buy bread').run
      end

      it "numbers its where's placeholders after the values it sets" do
        query.where(id: 2, done: true).update(title: 'Buy bread').run

        assert_equal [milk, eggs.with(title: 'Buy bread')], query.order(:id).run
      end

      it "numbers an or's and a range's placeholders after the values it sets" do
        query.where(id: 1..1).or(title: 'Buy eggs').update(title: 'Buy bread', done: false).run

        assert_equal [milk.with(title: 'Buy bread'), eggs.with(title: 'Buy bread', done: false)], query.order(:id).run
      end
    end

    it 'checks the values of an update whose SQL it has rendered' do
      query.where(id: 1).update(done: true).run
      assert_raises_with_message(ArgumentError, %(TablesFixtures::Todo.done is bool, not "yes" (String))) do
        query.where(id: 1).update(done: 'yes').run
      end
    end

    it 'binds a Hash for a JSON column as one value, its JSON, and sets it' do
      json = adapter.sql_type(TestDatabase.column(:json))
      integer = adapter.sql_type(TestDatabase.column(:integer))
      connection.execute("CREATE TABLE webhooks (id #{integer}, settings #{json}, payload #{json})")
      connection.execute(%(INSERT INTO webhooks VALUES (1, '{}', NULL)))
      webhooks = Skyward::ORM::Query.new(TestDatabase.source(TablesFixtures::Webhook), session)
      sent = traced { webhooks.where(id: 1).update(settings: { 'on' => [true] }, payload: nil).run }

      assert_equal(
        [
          empty.shown(
            %(UPDATE "webhooks" SET "settings" = ?, "payload" = ? WHERE "id" = ?),
            [%({"on":[true]}), nil, 1]
          ),
          [TablesFixtures::Webhook.new(id: 1, settings: { 'on' => [true] }, payload: nil)]
        ],
        [sent.first, webhooks.run]
      )
    end

    it 'binds an Array for an Array column as one value, and sets it' do
      create_arrays
      arrays = Skyward::ORM::Query.new(TestDatabase.source(TablesFixtures::Arrayed), session)
      sent = traced { arrays.where(id: 1).update(strings: ['a,b', ''], weekdays: %i[mon fri], tags: nil).run }
      encoded = [['a,b', ''], %w[mon fri]].map { |items| adapter.encode_array(items) }

      assert_equal [
        empty.shown(
          %(UPDATE "arrays" SET "strings" = ?, "weekdays" = ?, "tags" = ? WHERE "id" = ?),
          [*encoded, nil, 1]
        ),
        [[['a,b', ''], %i[mon fri], nil]]
      ],
                   [sent.first, arrays.run.map { |row| [row.strings, row.weekdays, row.tags] }]
    end

    describe "an Array, which isn't one value" do
      it 'refuses it' do
        assert_raises(ArgumentError) { query.where(id: 2).update(title: ['c']).run }
      end

      it 'refuses it before any SQL runs' do
        statements = traced do
          query.where(id: 2).update(title: ['c']).run
        rescue ArgumentError
          nil
        end

        assert_empty statements
      end
    end

    describe 'a column the database generates' do
      let(:searches) { Skyward::ORM::Query.new(TestDatabase.source(TablesFixtures::Searched), session) }

      it 'refuses it' do
        assert_raises_with_message(
          ArgumentError, "TablesFixtures::Searched.search is generated by the database, so it can't be written"
        ) do
          searches.where(id: 1).update(search: 'milk').run
        end
      end

      it 'refuses it before any SQL runs' do
        statements = traced do
          searches.where(id: 1).update(search: 'milk').run
        rescue ArgumentError
          nil
        end

        assert_empty statements
      end
    end

    it 'returns 0 when no row matches' do
      assert_equal 0, query.where(id: 3).update(done: true).run
    end

    it "updates the rows an explicit all's exclude leaves" do
      assert_equal(
        [empty.shown(%(UPDATE "todos" SET "title" = ? WHERE NOT ("done" = ?)), ['Buy bread', true])],
        traced { query.exclude(done: true).update(title: 'Buy bread').run }
      )
    end

    it "updates the rows a where or an or matches, grouping a range's ends" do
      assert_equal(
        [
          empty.shown(
            %(UPDATE "todos" SET "done" = ? WHERE ("id" >= ? AND "id" <= ?) OR "title" = ?),
            [false, 1, 1, 'Buy eggs']
          )
        ],
        traced { query.where(id: 1..1).or(title: 'Buy eggs').update(done: false).run }
      )
    end

    it 'changes every row of an explicit all' do
      assert_equal [2, [milk.with(done: true), eggs]], [query.update(done: true).run, query.order(:id).run]
    end

    it "returns a violation, with the database's message" do
      assert_equal empty.violated(violation, 'UPDATE todos SET list_id = 9 WHERE id = 2', :todos),
                   query.where(id: 2).update(list_id: 9).run
    end

    describe 'with the check on' do
      let(:check) { true }

      it 'checks its table class before writing' do
        assert_raises(Skyward::ORM::SchemaMismatch) { Skyward::ORM::Query.new(TestDatabase.source(notes), session).where(id: 1).update(id: 2).run }
      end
    end
  end

  describe '#update_each' do
    before { insert(milk, eggs) }

    let(:renamed) { [{ id: 1, title: 'Buy oat milk' }, { id: 2, title: 'Buy rye bread' }] }

    it "refuses an order, which PostgreSQL and SQLite don't both support" do
      expected = "TablesFixtures::Todo can't update_each a query with order, " \
                 "which PostgreSQL and SQLite don't both support"

      assert_raises_with_message(ArgumentError, expected) { query.order(:title).update_each(renamed) }
    end

    it 'returns 0 for no rows, without touching the database' do
      changed = nil
      statements = traced { changed = query.update_each([]).run }

      assert_equal [0, []], [changed, statements]
    end

    it 'runs nothing until run' do
      assert_empty(traced { query.update_each(renamed) })
    end

    it "keeps its rows when the Array it's given changes" do
      given = renamed.dup
      updating = query.update_each(given)
      given.clear

      assert_equal 2, updating.run
    end

    it 'gives each row its own values in one statement, and returns how many it changed' do
      changed = nil
      statements = traced { changed = query.update_each(renamed).run }

      assert_equal [2, 1, ['Buy oat milk', 'Buy rye bread']],
                   [changed, statements.size, query.order(:id).run.map(&:title)]
    end

    it 'changes only the columns given' do
      query.update_each([{ id: 2, title: 'Buy bread' }]).run

      assert_equal [milk, eggs.with(title: 'Buy bread')], query.order(:id).run
    end

    it 'skips a row that does not exist, without inserting it' do
      changed = query.update_each([*renamed, { id: 3, title: 'Buy jam' }]).run

      assert_equal [2, 2], [changed, query.count]
    end

    it 'leaves the rows its conditions leave out' do
      changed = query.where(done: false).update_each(renamed).run

      assert_equal [1, ['Buy oat milk', 'Buy eggs']], [changed, query.order(:id).run.map(&:title)]
    end

    it 'takes an SQL condition naming a column it also sets' do
      changed = query.where('title = ?', 'Buy eggs').update_each(renamed).run

      assert_equal [1, ['Buy milk', 'Buy rye bread']], [changed, query.order(:id).run.map(&:title)]
    end

    it "groups an or's conditions apart from the key it matches" do
      changed = query.where(id: 1).or(done: true).update_each([{ id: 2, title: 'Buy bread' }]).run

      assert_equal [1, ['Buy milk', 'Buy bread']], [changed, query.order(:id).run.map(&:title)]
    end

    it 'sets values of every kind, NULLs included' do
      changes = [
        { id: 1, list_id: 2, priority: :low, due_on: Date.new(2027, 1, 2), done: true,
          created_at: Time.utc(2027, 1, 2, 3, 4, 5) },
        { id: 2, list_id: 1, priority: :high, due_on: nil, done: false, created_at: Time.utc(2027, 1, 3) }
      ]
      query.update_each(changes).run

      assert_equal [milk.with(**changes.first), eggs.with(**changes.last)], query.order(:id).run
    end

    it 'sets a column to NULL when every row does' do
      query.update_each([{ id: 2, due_on: nil }]).run

      assert_equal [milk, eggs.with(due_on: nil)], query.order(:id).run
    end

    def create(name, **columns)
      definitions = columns.map { |column, type| "#{column} #{adapter.sql_type(TestDatabase.column(*type))}" }
      connection.execute("CREATE TABLE #{name} (#{definitions.join(', ')})")
      connection.execute("INSERT INTO #{name} (#{columns.keys.first}) VALUES (1)")
    end

    it 'round-trips JSON' do
      create(:webhooks, id: [:integer], settings: [:json], payload: [:json])
      webhooks = Skyward::ORM::Query.new(TestDatabase.source(TablesFixtures::Webhook), session)
      changes = { id: 1, settings: { 'on' => [true, nil, 'é'] }, payload: nil }
      webhooks.update_each([changes]).run

      assert_equal [changes], webhooks.run.map(&:to_h)
    end

    it 'round-trips bytes' do
      create(:uploads, id: [:integer], content: [:bytes], thumbnail: [:bytes])
      uploads = Skyward::ORM::Query.new(TestDatabase.source(TablesFixtures::Upload), session)
      changes = { id: 1, content: "\x00\xff'\\".b, thumbnail: ''.b }
      uploads.update_each([changes]).run

      assert_equal [changes], uploads.run.map(&:to_h)
    end

    it 'round-trips decimals' do
      create(:products, id: [:integer], price: [:decimal], discount: [:decimal])
      products = Skyward::ORM::Query.new(TestDatabase.source(TablesFixtures::Product), session)
      changes = { id: 1, price: BigDecimal('12345678901234567890.123456789'), discount: nil }
      products.update_each([changes]).run

      assert_equal [changes], products.run.map(&:to_h)
    end

    it 'round-trips Arrays' do
      create_arrays
      arrays = Skyward::ORM::Query.new(TestDatabase.source(TablesFixtures::Arrayed), session)
      arrays.update_each([{ id: 1, strings: ['a,b', '', 'NULL', '"'], tags: nil }]).run

      assert_equal([[['a,b', '', 'NULL', '"'], nil]], arrays.run.map { |row| [row.strings, row.tags] })
    end

    it 'matches and round-trips a UUID primary key' do
      code = '0000000a-0000-0000-0000-000000000001'
      uuid = adapter.sql_type(TestDatabase.column(:uuid))
      connection.execute("CREATE TABLE coded (code #{uuid} PRIMARY KEY, name TEXT)")
      connection.execute("INSERT INTO coded VALUES ('#{code}', 'a')")
      rows = Skyward::ORM::Query.new(TestDatabase.source(TablesFixtures::Coded), session)
      rows.update_each([{ code:, name: 'b' }]).run

      assert_equal [{ code:, name: 'b' }], rows.run.map(&:to_h)
    end

    it 'updates the rows of an aliased query' do
      aliased = later_alias.where(later_alias[:done].eq(false))
      changed = aliased.update_each(renamed).run

      assert_equal [1, ['Buy oat milk', 'Buy eggs']], [changed, query.order(:id).run.map(&:title)]
    end

    it 'takes a condition that a query selects' do
      insert(milk.with(id: 3, list_id: 1))
      query.where(list_id: home_query).update_each([*renamed, { id: 3, title: 'Buy jam' }]).run

      assert_equal ['Buy milk', 'Buy eggs', 'Buy jam'], query.order(:id).run.map(&:title)
    end

    it 'returns the rows it changed' do
      changed = query.update_each(renamed).returning(title).run

      assert_equal [title.new(id: 1, title: 'Buy oat milk'), title.new(id: 2, title: 'Buy rye bread')],
                   changed.sort_by(&:id)
    end

    it "returns a violation, with the database's message" do
      assert_equal empty.violated(violation, 'UPDATE todos SET list_id = 9 WHERE id = 2', :todos),
                   query.update_each([{ id: 2, list_id: 9 }]).run
    end

    describe 'with numbered placeholders' do
      let(:adapter) { numbered }

      it "numbers a grouped subquery's placeholders after the rows'" do
        prefix = Skyward.fragment('coalesce(?, ?)', todo[:title], '-')
        grouped = query.group(prefix).having(prefix.eq('Buy milk')).select(TablesFixtures::TodoId, id: todo[:id].max)

        assert_equal 1, query.where(id: grouped).update_each(renamed).run
      end

      it "numbers its conditions' placeholders after the rows'" do
        query.where(done: false).update_each(renamed).run

        assert_equal ['Buy oat milk', 'Buy eggs'], query.order(:id).run.map(&:title)
      end
    end
  end

  describe '#delete' do
    before { insert(milk.with(list_id: 1), eggs) }

    it 'refuses a left join' do
      expected = "TablesFixtures::Todo can't delete a query with join, which PostgreSQL and SQLite don't both support"

      assert_raises_with_message(ArgumentError, expected) { query.left_join(list, list_id: :id).where(id: 1).delete }
    end

    it 'refuses having, naming delete' do
      expected = "TablesFixtures::Todo can't delete a query with having, which PostgreSQL and SQLite don't both support"

      assert_raises_with_message(ArgumentError, expected) { query.where(done: true).having(id: 1).delete }
    end

    it 'refuses a limit or offset, naming delete' do
      expected = "TablesFixtures::Todo can't delete a query with limit or offset, " \
                 "which PostgreSQL and SQLite don't both support"

      assert_raises_with_message(ArgumentError, expected) { query.where(done: true).limit(1).offset(1).delete }
    end

    it 'refuses a query with no conditions, naming delete' do
      expected = "TablesFixtures::Todo can't delete a query with no conditions, which would change every row. " \
                 'Narrow it with where or exclude, or start from TablesFixtures::Todo.all to change every row.'

      assert_raises_with_message(ArgumentError, expected) { query.where.delete }
    end

    it 'deletes the rows that match, and returns how many it deleted' do
      deleted = query.where(done: true).delete.run

      assert_equal [1, [milk.with(list_id: 1)]], [deleted, query.run]
    end

    it 'runs nothing until run' do
      assert_empty(traced { query.where(id: 2).delete })
    end

    it 'runs one DELETE, returning nothing' do
      assert_equal([empty.shown(%(DELETE FROM "todos" WHERE "id" = ?), [2])], traced { query.where(id: 2).delete.run })
    end

    it 'renders its SQL once for each shape' do
      query.where(id: 1).delete.run
      query.where(id: 2).delete.run

      assert_same sent.dig(0, 0), sent.dig(1, 0)
    end

    it 'renders its SQL apart for the row class it returns' do
      deleting = query.where(id: 3).delete
      deleting.run
      deleting.returning(title).run

      assert_equal empty.shown(%(DELETE FROM "todos" WHERE "id" = ? RETURNING "id", "title"), [3]), sent.last
    end

    it 'returns 0 when no row matches' do
      assert_equal 0, query.where(id: 3).delete.run
    end

    it "deletes the rows an explicit all's exclude leaves" do
      query.exclude(done: false).delete.run

      assert_equal [milk.with(list_id: 1)], query.run
    end

    it "deletes the rows a where or an or matches, grouping a range's ends" do
      assert_equal(
        [
          empty.shown(%(DELETE FROM "todos" WHERE ("id" >= ? AND "id" <= ?) OR "title" = ?), [2, 2, 'Buy bread'])
        ],
        traced { query.where(id: 2..2).or(title: 'Buy bread').delete.run }
      )
    end

    it 'deletes the rows of an aliased query' do
      sql = %(DELETE FROM "todos" AS "later" WHERE "later"."id" = ?)
      deleted = later_alias.where(later_alias[:id].eq(2)).delete.run
      statement = sent.last

      assert_equal [empty.shown(sql, [2]), 1, nil], [statement, deleted, query.find_by(id: 2)]
    end

    it 'deletes the rows whose column a query selects' do
      sql = %(DELETE FROM "todos" WHERE "list_id" IN (SELECT "id" FROM "lists" WHERE "name" = ?))
      query.where(list_id: home_query).delete.run

      assert_equal empty.shown(sql, ['Home']), sent.last
    end

    it 'deletes every row of an explicit all' do
      assert_equal [2, []], [query.delete.run, query.run]
    end

    describe 'an explicit all' do
      it 'refuses one that an exclude given nothing narrowed' do
        assert_raises(ArgumentError) { query.exclude.delete }
      end

      it 'refuses one merged with a where given nothing' do
        assert_raises_with_message(ArgumentError, /no conditions/) { query.merge(query.where).delete }
      end

      it 'refuses a where given nothing merged with one' do
        assert_raises_with_message(ArgumentError, /no conditions/) { query.where.merge(query).delete }
      end
    end

    it 'deletes every row of two explicit alls merged' do
      assert_equal [2, []], [query.merge(query).delete.run, query.run]
    end

    it 'returns the violation of a row another restricts' do
      assert_equal empty.violated(violation, 'DELETE FROM lists WHERE id = 1', :lists),
                   Skyward::ORM::Query.new(TestDatabase.source(TablesFixtures::List), session).where(id: 1).delete.run
    end

    describe 'with the check on' do
      let(:check) { true }

      it 'checks its table class before writing' do
        assert_raises(Skyward::ORM::SchemaMismatch) { Skyward::ORM::Query.new(TestDatabase.source(notes), session).where(id: 1).delete.run }
      end
    end
  end
end
