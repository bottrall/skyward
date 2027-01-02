# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/tables/tables_fixtures'

module ClausesFixtures
  Done = Skyward.data { field :done, :untyped, description: 'The done.' }

  ListOpen = Skyward.data do
    field :name, :string, description: "The list's name."
    field :open, :integer, description: 'How many open todos.'
  end

  Totals = Skyward.data do
    field :total, :decimal, description: 'The sum.'
    field :lowest, :decimal, description: 'The lowest.'
    field :highest, :decimal, description: 'The highest.'
    field :count, :integer, description: 'How many.'
  end

  Flaggable = Skyward.data do
    pick TablesFixtures::Todo, :done
    field :flag, :boolean, description: 'Whether it is done.'
  end

  Flagged = Skyward.data do
    field :flag, :boolean, description: 'Whether it is done.'
  end

  Uppered = Skyward.data do
    field :title, :string, description: 'The uppercase title.'
    field :count, :integer, description: 'How many.'
  end

  Spent = Skyward.data do
    field :total, :decimal, description: 'What the products cost.'
  end
end

describe Skyward::ORM::Queries::Clauses do
  todo = TablesFixtures::Todo
  list = TablesFixtures::List
  with_list = TablesFixtures::TodoWithList
  product = TablesFixtures::Product
  columns = %("id", "list_id", "title", "priority", "due_on", "done", "created_at")
  select = %(SELECT #{columns} FROM "todos")
  select_products = %(SELECT "id", "price", "discount" FROM "products")
  joined = %(SELECT "todos"."id", "todos"."list_id", "todos"."title", "todos"."priority", "todos"."due_on", ) +
           %("todos"."done", "todos"."created_at" FROM "todos" JOIN "lists" ON "todos"."list_id" = "lists"."id")

  let(:empty) { TestDatabase.empty }
  let(:adapter) { empty.adapter }
  let(:numbered) { empty.numbered }
  let(:offset_alone) do
    offsetting = empty.adapter
    Module.new do
      extend offsetting

      def self.unlimited = nil
    end
  end
  let(:check) { false }
  let(:connection) do
    types = empty.adapter
    definitions = todo.schema.columns.values.map do |column|
      "#{column.name} #{types.sql_type(column)}"
    end
    empty.connect.tap do |connection|
      connection.execute("CREATE TABLE todos (#{definitions.join(', ')}, PRIMARY KEY (id))")
      integer, string = %i[integer string].map { |type| types.sql_type(TestDatabase.column(type)) }
      connection.execute("CREATE TABLE lists (id #{integer} PRIMARY KEY, name #{string} NOT NULL)")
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
  let(:on_list) { todo[:list_id].eq(list[:id]) }
  let(:lists) { Skyward::ORM::Query.new(TestDatabase.source(list), session) }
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
  let(:done_expression) { todo[:done].eq(true) }
  let(:done_ids) { query.where(done: true).select(TablesFixtures::TodoId).as(:finished) }
  let(:distinct_titles) { query.select(Skyward.data { pick TablesFixtures::Todo, :title }).distinct }
  let(:home) { list.new(id: 1, name: 'Home') }
  let(:products) do
    decimal = adapter.sql_type(TestDatabase.column(:decimal))
    connection.execute(
      "CREATE TABLE products (id #{adapter.sql_type(TestDatabase.column(:integer))} PRIMARY KEY, " \
      "price #{decimal} NOT NULL, discount #{decimal})"
    )
    prices = %w[10.5 9 100 2].map { |price| BigDecimal(price) }
    insert(*prices.map.with_index(1) { |price, id| product.new(id:, price:, discount: nil) })
    Skyward::ORM::Query.new(TestDatabase.source(product), session)
  end
  let(:uploads) do
    integer, bytes = %i[integer bytes].map { |type| adapter.sql_type(TestDatabase.column(type)) }
    connection.execute(
      "CREATE TABLE uploads (id #{integer} PRIMARY KEY, content #{bytes} NOT NULL, thumbnail #{bytes})"
    )
    ["\xFF", '', "a\x00", 'a', 'é'].each.with_index(1) do |content, id|
      connection.execute(
        "INSERT INTO uploads (id, content) VALUES (#{adapter.placeholder(1)}, #{adapter.placeholder(2)})",
        [id, adapter.encode_bytes(content)]
      )
    end
    Skyward::ORM::Query.new(TestDatabase.source(TablesFixtures::Upload), session)
  end

  def insert(*rows)
    rows.each do |row|
      placeholders = Array.new(row.to_h.size) { |index| adapter.placeholder(index + 1) }
      connection.execute(
        %(INSERT INTO "#{row.class.table_name}" VALUES (#{placeholders.join(', ')})),
        row.to_h.values.map { |value| adapter.encode(value) }
      )
    end
  end

  def traced
    yield
    sent
  end

  describe '#initialize' do
    it 'is frozen' do
      assert_predicate query, :frozen?
    end

    it "leaves the arrays it's given unfrozen" do
      conditions = [Skyward::ORM::Queries::Terms::Raw.new(sql: 'done')]
      Skyward::ORM::Query.new(TestDatabase.source(todo), session, conditions:)

      refute_predicate conditions, :frozen?
    end
  end

  describe '#join' do
    it 'returns a new frozen query, leaving the one it started from as it was' do
      assert_equal [true, [select, []]], [query.join(list, list_id: :id).frozen?, query.to_sql]
    end

    it "joins on the starting table's column equalling the joined table's, qualifying every column" do
      assert_equal [joined, []], query.join(list, list_id: :id).to_sql
    end

    it 'joins on each pair, with AND' do
      assert_equal [%(#{joined} AND "todos"."title" = "lists"."name"), []],
                   query.join(list, list_id: :id, title: :name).to_sql
    end

    it 'joins on the columns in the same order whatever their order' do
      reversed = query.join(list, title: :name, list_id: :id)

      assert_equal [%(#{joined} AND "todos"."title" = "lists"."name"), []], reversed.to_sql
    end

    it 'joins on an expression of both tables' do
      assert_equal [joined, []], query.join(list, on_list).to_sql
    end

    it 'binds a value in the condition before those in where' do
      sql = %(#{joined.sub('ON "todos"."list_id" = "lists"."id"', 'ON "lists"."name" = ?')} WHERE "todos"."done" = ?)

      assert_equal empty.shown(sql, ['Home', false]), query.join(list, list[:name].eq('Home')).where(done: false).to_sql
    end

    it 'joins on SQL, binding its values' do
      sql = joined.sub('ON "todos"."list_id" = "lists"."id"', 'ON (lists.name = ?)')

      assert_equal empty.shown(sql, ['Home']), query.join(list, 'lists.name = ?', 'Home').to_sql
    end

    it 'joins a table on a condition using one already joined' do
      joining = query.join(list, on_list)
      sql = %(#{joined} JOIN "notes" ON "lists"."id" = "notes"."id")

      assert_equal [sql, []], joining.join(notes, list[:id].eq(notes[:id])).to_sql
    end

    describe 'with numbered placeholders' do
      let(:adapter) { numbered }

      it 'numbers a value in the condition before one in where' do
        condition = joined.sub('ON "todos"."list_id" = "lists"."id"', 'ON "lists"."name" = $1')
        sql = %(#{condition} WHERE "todos"."done" = $2)

        assert_equal [sql, ['Home', adapter.encode(false)]],
                     query.join(list, list[:name].eq('Home')).where(done: false).to_sql
      end
    end

    it "selects the README's TodoWithList, reading the joined table's column through its expression" do
      insert(home, milk.with(list_id: 1), eggs)
      rows = query.join(list, list_id: :id).select(with_list, list_name: 'lists.name')
      expected = [
        [%(SELECT "todos"."id", "todos"."title", lists.name AS "list_name" FROM "todos" ) +
          %(JOIN "lists" ON "todos"."list_id" = "lists"."id"), []],
        [with_list.new(id: 1, title: 'Buy milk', list_name: 'Home')]
      ]

      assert_equal expected, [rows.to_sql, rows.run]
    end

    it 'returns rows of the starting table, one for each row it matches' do
      insert(list.new(id: 1, name: 'Buy milk'), list.new(id: 2, name: 'Buy milk'), milk, eggs)

      assert_equal [milk, milk], query.join(list, title: :name).run
    end

    it "qualifies where's columns with the starting table" do
      sql = %(#{joined} WHERE "todos"."done" = ? AND ("todos"."due_on" IN (?) OR "todos"."due_on" IS NULL))

      assert_equal empty.shown(sql, [false, eggs.due_on]),
                   query.join(list, list_id: :id).where(done: false, due_on: [nil, eggs.due_on]).to_sql
    end

    it 'qualifies the column whose NULL rows exclude keeps' do
      sql = %(#{joined} WHERE (NOT ("todos"."due_on" = ?) OR "todos"."due_on" IS NULL))

      assert_equal empty.shown(sql, [eggs.due_on]), query.join(list, list_id: :id).exclude(due_on: eggs.due_on).to_sql
    end

    it 'qualifies the columns or groups' do
      sql = %(#{joined} WHERE ("todos"."done" = ? AND "todos"."list_id" = ?) OR "todos"."priority" = ?)

      assert_equal empty.shown(sql, [false, 3, 'high']),
                   query.join(list, list_id: :id).where(done: false, list_id: 3).or(priority: :high).to_sql
    end

    it "qualifies group's and order's columns" do
      assert_equal [%(#{joined} GROUP BY "todos"."list_id" ORDER BY "todos"."title" ASC), []],
                   query.join(list, list_id: :id).group(:list_id).order(:title).to_sql
    end

    it "matches the joined table's columns with SQL" do
      work = eggs.with(list_id: 2)
      insert(home, list.new(id: 2, name: 'Work'), milk.with(list_id: 1), work)

      assert_equal [work], query.join(list, list_id: :id).where('lists.name = ?', 'Work').run
    end

    it "gives first the starting table's primary key to order by, which the joined table has too" do
      first = milk.with(list_id: 1)
      insert(home, eggs.with(list_id: 1), first)

      assert_equal first, query.join(list, list_id: :id).first
    end

    it "counts the rows it matches, through a subquery when they're limited" do
      insert(home, milk.with(list_id: 1), eggs)
      joining = query.join(list, list_id: :id)

      assert_equal [1, 1], [joining.count, joining.limit(5).count]
    end

    it 'has no row when nothing matches' do
      insert(home, milk)

      refute_predicate query.join(list, list_id: :id), :exists?
    end

    it "refuses something that isn't a class" do
      assert_raises_with_message(ArgumentError, "TablesFixtures::Todo can't join :lists, which isn't a table class") do
        query.join(:lists, list_id: :id)
      end
    end

    it "refuses a class that isn't a Record" do
      assert_raises_with_message(ArgumentError, "TablesFixtures::Todo can't join String, which isn't a table class") do
        query.join(String, id: :id)
      end
    end

    it 'refuses a Record with no table' do
      assert_raises_with_message(
        ArgumentError,
        "TablesFixtures::Todo can't join TablesFixtures::Typed, which isn't a table class"
      ) do
        query.join(TablesFixtures::Typed, id: :integer)
      end
    end

    it 'refuses the table it started from' do
      assert_raises_with_message(
        ArgumentError,
        "TablesFixtures::Todo can't join TablesFixtures::Todo, since todos is already in the query"
      ) do
        query.join(todo, id: :id)
      end
    end

    it 'refuses a table it already joins' do
      assert_raises_with_message(
        ArgumentError,
        "TablesFixtures::Todo can't join TablesFixtures::List, since lists is already in the query"
      ) do
        query.join(list, list_id: :id).left_join(list, list_id: :id)
      end
    end

    it 'refuses both columns and a condition' do
      expected = "TablesFixtures::Todo can't join TablesFixtures::List on both columns and a condition. " \
                 'Give one or the other'

      assert_raises_with_message(ArgumentError, expected) do
        query.join(list, on_list, list_id: :id)
      end
    end

    it "refuses a column the starting table doesn't have" do
      assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo has no column lsit_id. Did you mean list_id?') do
        query.join(list, lsit_id: :id)
      end
    end

    it "refuses a column the joined table doesn't have" do
      assert_raises_with_message(ArgumentError, 'TablesFixtures::List has no column nmae. Did you mean name?') do
        query.join(list, list_id: :nmae)
      end
    end

    it 'refuses nothing to join on' do
      expected = "TablesFixtures::Todo can't join TablesFixtures::List on nothing. Give it columns, " \
                 'such as list_id: :id, or a condition'

      assert_raises_with_message(ArgumentError, expected) { query.join(list) }
    end

    it "refuses a condition naming a table the query doesn't join" do
      expected = "TablesFixtures::Todo can't join TablesFixtures::List on TablesFixtures::Product.id, " \
                 "since the query doesn't join TablesFixtures::Product yet"

      assert_raises_with_message(ArgumentError, expected) do
        query.join(list, todo[:id].eq(product[:id]))
      end
    end
  end

  describe 'joining a named query' do
    it 'refuses a name already in the query' do
      expected = "TablesFixtures::Todo can't join Query :finished, since finished is already in the query"

      assert_raises_with_message(ArgumentError, expected) do
        query.join(done_ids, id: :id).join(done_ids, id: :id)
      end
    end

    it 'writes the query inline, under its name' do
      sql = joined.sub(
        'JOIN "lists" ON "todos"."list_id" = "lists"."id"',
        'JOIN (SELECT "id" FROM "todos" WHERE "done" = ?) AS "finished" ' \
        'ON "todos"."id" = "finished"."id"'
      )

      assert_equal empty.shown(sql, [true]), query.join(done_ids, id: :id).to_sql
    end

    it 'joins on its columns' do
      insert(milk, eggs)

      assert_equal [eggs], query.join(done_ids, todo[:id].eq(done_ids[:id])).run
    end

    describe 'with the check on' do
      let(:check) { true }

      it 'checks the tables the query reads' do
        named = Skyward::ORM::Query.new(TestDatabase.source(notes), session).select(
          Skyward.data do
            field :id, :untyped
          end
        ).as(:ids)

        assert_raises(Skyward::ORM::SchemaMismatch) { Skyward::ORM::Query.new(TestDatabase.source(list), session).cross_join(named).run }
      end
    end
  end

  describe '#left_join' do
    it 'joins with LEFT JOIN' do
      assert_equal [joined.sub('JOIN', 'LEFT JOIN'), []], query.left_join(list, list_id: :id).to_sql
    end

    it 'fills a member from the joined table with nil when no row matches' do
      insert(home, milk.with(list_id: 1), eggs)
      expected = [
        with_list.new(id: 1, title: 'Buy milk', list_name: 'Home'),
        with_list.new(id: 2, title: 'Buy eggs', list_name: nil)
      ]

      assert_equal expected,
                   query.left_join(list, list_id: :id).order(:id).select(with_list, list_name: 'lists.name').run
    end

    it 'joins on an expression, keeping rows that match no row of the joined table' do
      insert(home, list.new(id: 2, name: 'Work'), milk.with(list_id: 1), eggs.with(list_id: 2))
      expected = [
        with_list.new(id: 1, title: 'Buy milk', list_name: 'Home'),
        with_list.new(id: 2, title: 'Buy eggs', list_name: nil)
      ]
      joining = query.left_join(list, on_list.and(list[:name].eq('Home')))

      assert_equal expected, joining.order(:id).select(with_list, list_name: 'lists.name').run
    end
  end

  describe '#cross_join' do
    it "refuses something that isn't a table class" do
      assert_raises_with_message(ArgumentError, "TablesFixtures::Todo can't join :lists, which isn't a table class") do
        query.cross_join(:lists)
      end
    end

    it 'refuses a table already in the query' do
      assert_raises_with_message(
        ArgumentError,
        "TablesFixtures::Todo can't join TablesFixtures::List, since lists is already in the query"
      ) do
        query.cross_join(list).cross_join(list)
      end
    end

    it 'joins without a condition' do
      sql = joined.sub('JOIN "lists" ON "todos"."list_id" = "lists"."id"', 'CROSS JOIN "lists"')

      assert_equal [sql, []], query.cross_join(list).to_sql
    end
  end

  describe '#where' do
    it 'returns a new frozen query' do
      assert_predicate query.where(done: false), :frozen?
    end

    it 'leaves the query it started from as it was' do
      query.where(done: false)

      assert_equal [select, []], query.to_sql
    end

    it 'matches a value with =, bound as the adapter encodes it' do
      assert_equal empty.shown(%(#{select} WHERE "done" = ?), [false]), query.where(done: false).to_sql
    end

    it 'matches nil with IS NULL' do
      assert_equal [%(#{select} WHERE "due_on" IS NULL), []], query.where(due_on: nil).to_sql
    end

    it 'matches an array with IN' do
      assert_equal empty.shown(%(#{select} WHERE "priority" IN (?, ?)), %w[high normal]),
                   query.where(priority: %i[high normal]).to_sql
    end

    describe 'on an Array column' do
      let(:arrays) { Skyward::ORM::Query.new(TestDatabase.source(TablesFixtures::Arrayed), session) }

      it 'matches it to nil' do
        assert_equal %(WHERE "tags" IS NULL), arrays.where(tags: nil).to_sql.first[/WHERE.*/]
      end

      it 'refuses an Array, which could mean IN or the whole Array' do
        assert_raises_with_message(
          ArgumentError,
          'TablesFixtures::Arrayed.tags is an Array column, which where matches only to nil. ' \
          'Match its contents with an SQL string.'
        ) do
          arrays.where(tags: %w[milk])
        end
      end
    end

    it 'returns no rows for an empty array' do
      insert(milk)

      assert_empty query.where(id: []).run
    end

    it 'returns the rows that are NULL and the rows in the array' do
      insert(milk, eggs)

      assert_equal [milk, eggs], query.where(due_on: [nil, eggs.due_on]).run
    end

    describe 'with a range' do
      today = Date.new(2026, 10, 18)
      later = Date.new(2026, 10, 25)

      it 'returns the rows in the range' do
        insert(milk, eggs, eggs.with(id: 3, due_on: later))

        assert_equal [eggs], query.where(due_on: today...later).run
      end

      it "refuses an end its column's type doesn't take" do
        assert_raises_with_message(ArgumentError, %(TablesFixtures::Todo.due_on is Date?, not "2026-10-25" (String))) do
          query.where(due_on: '2026-10-25'..)
        end
      end
    end

    describe 'on a BigDecimal column' do
      it 'matches a value with =, binding an Integer as the BigDecimal it is' do
        assert_equal [empty.shown(%(#{select_products} WHERE "price" = ?), ['2.0']), [BigDecimal(2)]],
                     [products.where(price: 2).to_sql, products.where(price: 2).run.map(&:price)]
      end

      it 'binds each value of an array the same way' do
        assert_equal [empty.shown(%(#{select_products} WHERE "price" IN (?, ?)), %w[2.0 10.5]), [10.5, 2]],
                     [products.where(price: [2, BigDecimal('10.5')]).to_sql,
                      products.where(price: [2, BigDecimal('10.5')]).run.map(&:price)]
      end

      it "compares a range's ends by value, across 9 and 10" do
        assert_equal [empty.shown(%(#{select_products} WHERE "price" >= ? AND "price" < ?), %w[9.0 100.0]),
                      [10.5, 9]],
                     [products.where(price: 9...100).to_sql, products.where(price: 9...100).run.map(&:price)]
      end
    end

    describe 'on a bytes column' do
      it 'matches a String by its bytes, whatever its encoding' do
        assert_equal([[5], [5], [1]], ['é', 'é'.b, "\xFF"].map { |content| uploads.where(content:).run.map(&:id) })
      end

      it "compares a range's ends byte by byte" do
        assert_equal [3, 4], uploads.where(content: 'a'..'b').run.map(&:id).sort
      end
    end

    describe 'with SQL' do
      it 'adds the SQL in parentheses, binding its values as the adapter encodes them' do
        assert_equal empty.shown(%(#{select} WHERE (title LIKE ? AND done = ?)), ['%milk%', false]),
                     query.where('title LIKE ? AND done = ?', '%milk%', false).to_sql
      end

      it 'returns the rows the SQL matches' do
        insert(milk, eggs)

        assert_equal [milk], query.where('title LIKE ?', '%milk%').run
      end

      it 'leaves a ? in a string as it is' do
        assert_equal [%(#{select} WHERE (title <> 'why?' AND id = #{adapter.placeholder(1)})), [1]],
                     query.where("title <> 'why?' AND id = ?", 1).to_sql
      end
    end

    describe 'with numbered placeholders' do
      let(:adapter) { numbered }

      it 'joins repeated wheres with AND, numbering placeholders across them' do
        expected = [%(#{select} WHERE "done" = $1 AND "priority" IN ($2, $3) AND "title" = $4),
                    [adapter.encode(false), 'high', 'normal', 'Buy milk']]

        assert_equal expected, query.where(done: false, priority: %i[high normal]).where(title: 'Buy milk').to_sql
      end

      it 'gives the same value its own placeholder in each condition' do
        sql = %(#{select} WHERE (title = $1) AND "list_id" = $2)

        assert_equal [sql, ['1', 1]], query.where('title = ?', '1').where(list_id: 1).to_sql
      end

      it 'gives a where value its own placeholder from a having value' do
        sql = %(#{select} WHERE (title <> $1) GROUP BY "list_id" HAVING count("todos"."id") > $2)

        assert_equal [sql, [5, 5]], query.where('title <> ?', 5).group(:list_id).having(todo[:id].count.gt(5)).to_sql
      end

      it 'gives each occurrence of a repeated fragment its own placeholder when not grouping' do
        expression = Skyward.fragment('lower(?)', 'MILK').eq(['milk', nil])
        sql = %(#{select} WHERE ((lower($1)) IN ($2) OR (lower($3)) IS NULL))

        assert_equal [sql, %w[MILK milk MILK]], query.where(expression).to_sql
      end

      it "numbers an SQL string's placeholders on from the query's other binds" do
        assert_equal [%(#{select} WHERE "done" = $1 AND (title = $2 OR title = $3)),
                      [adapter.encode(false), 'Buy milk', 'Buy eggs']],
                     query.where(done: false).where('title = ? OR title = ?', 'Buy milk', 'Buy eggs').to_sql
      end
    end

    describe 'with an expression' do
      it 'refuses values beside it' do
        assert_raises_with_message(
          ArgumentError,
          "TablesFixtures::Todo can't bind values beside an expression, which carries its own"
        ) do
          query.where(todo[:done], true)
        end
      end

      it 'refuses the false that comparing an expression with == gives, which would match every row' do
        assert_raises_with_message(
          ArgumentError,
          "TablesFixtures::Todo can't match false, only columns, SQL or an expression. " \
          'Compare an expression with eq, not =='
        ) do
          query.where(false)
        end
      end

      it 'joins its conditions with the others, binding the values of each in order' do
        sql = %(#{select} WHERE "todos"."id" = ? AND "todos"."title" = ? AND "done" = ?)

        assert_equal empty.shown(sql, [1, 'Buy milk', false]),
                     query.where(todo[:id].eq(1).and(todo[:title].eq('Buy milk')), done: false).to_sql
      end

      it 'takes expressions among the values of an SQL string' do
        insert(milk, eggs)

        assert_equal [milk], query.where('lower(?) = ?', todo[:title], 'buy milk').run
      end

      it "compares two columns, and a joined table's column with a value" do
        connection.execute("INSERT INTO lists (id, name) VALUES (1, 'Buy eggs')")
        insert(milk.with(list_id: 1), eggs.with(list_id: 1))
        joining = query.join(list, list_id: :id)

        assert_equal(
          [[2], [1, 2], []],
          [todo[:title].eq(list[:name]), list[:name].eq('Buy eggs'), list[:name].lt('B')]
            .map { |expression| joining.where(expression).run.map(&:id).sort }
        )
      end

      it 'finds the rows a left join matched nothing for' do
        connection.execute("INSERT INTO lists (id, name) VALUES (1, 'Home')")
        insert(milk.with(list_id: 1), eggs.with(list_id: 2))

        assert_equal [2], query.left_join(list, list_id: :id).where(list[:id].eq(nil)).run.map(&:id)
      end

      it 'compares a fragment with a BigDecimal by value, across 9 and 10' do
        price = Skyward.fragment('coalesce(?, ?)', product[:price], BigDecimal(0))

        assert_equal(
          [[1, 3], [1, 4], [1, 2]],
          [price.gt(BigDecimal(9)), price.eq([2, BigDecimal('10.50')]), price.eq(BigDecimal(9)..11)]
            .map { |expression| products.where(expression).run.map(&:id).sort }
        )
      end

      it 'compares a fragment with a decimal column by value, on either side' do
        nine = Skyward.fragment("coalesce(?, '9')", product[:discount])

        assert_equal(
          [[1, 3], [1, 3]],
          [nine.lt(product[:price]), product[:price].gt(nine)]
            .map { |expression| products.where(expression).run.map(&:id).sort }
        )
      end
    end

    it "refuses a column the table doesn't have, suggesting the nearest" do
      assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo has no column dnoe. Did you mean done?') do
        query.where(dnoe: false)
      end
    end

    it "refuses a value its column's type doesn't take" do
      assert_raises_with_message(ArgumentError, %(TablesFixtures::Todo.done is bool, not "yes" (String))) do
        query.where(done: 'yes')
      end
    end
  end

  describe '#exclude' do
    it "refuses a column the table doesn't have" do
      assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo has no column dnoe. Did you mean done?') do
        query.exclude(dnoe: true)
      end
    end

    it "refuses a value its column's type doesn't take" do
      assert_raises_with_message(ArgumentError, %(TablesFixtures::Todo.done is bool, not "yes" (String))) do
        query.exclude(done: 'yes')
      end
    end

    describe 'on an Array column, as where does' do
      let(:arrays) { Skyward::ORM::Query.new(TestDatabase.source(TablesFixtures::Arrayed), session) }

      it 'refuses anything else' do
        assert_raises(ArgumentError) { arrays.exclude(tags: []) }
      end

      it 'takes nil' do
        assert_equal %(WHERE NOT ("tags" IS NULL)), arrays.exclude(tags: nil).to_sql.first[/WHERE.*/]
      end
    end

    it 'returns the query as it is when there is nothing to exclude' do
      assert_equal empty.shown(%(#{select} WHERE "done" = ?), [true]), query.where(done: true).exclude.to_sql
    end

    it 'negates the conditions with NOT' do
      assert_equal empty.shown(%(#{select} WHERE NOT ("done" = ?)), [true]), query.exclude(done: true).to_sql
    end

    it 'negates several conditions together, joined with AND to the conditions before it' do
      sql = %(#{select} WHERE "list_id" = ? AND NOT ("done" = ? AND "priority" = ?))

      assert_equal empty.shown(sql, [3, true, 'high']),
                   query.where(list_id: 3).exclude(done: true, priority: :high).to_sql
    end

    it "returns the rows that don't match, including those whose column is NULL" do
      later = eggs.with(id: 3, due_on: Date.new(2026, 10, 25))
      insert(milk, eggs, later)

      assert_equal [milk, later], query.exclude(due_on: eggs.due_on, done: true).run
    end

    it 'leaves out the NULL rows when the array holds nil' do
      later = eggs.with(id: 3, due_on: Date.new(2026, 10, 25))
      insert(milk, eggs, later)

      assert_equal [later], query.exclude(due_on: [nil, eggs.due_on]).run
    end

    it 'keeps the rows where an expression is NULL' do
      insert(milk, eggs)
      late = todo[:due_on].lt(todo[:created_at])

      assert_equal(
        [[1, 2], [1, 2], [1]],
        [query.exclude(late), query.where(late.not), query.exclude(todo[:done])]
          .map { |excluding| excluding.run.map(&:id).sort }
      )
    end
  end

  describe '#or' do
    it 'refuses a query with no conditions to or with' do
      assert_raises_with_message(
        ArgumentError,
        'TablesFixtures::Todo has no conditions to or with. Start with where or exclude.'
      ) do
        query.or(done: true)
      end
    end

    it "refuses a value its column's type doesn't take" do
      assert_raises_with_message(ArgumentError, %(TablesFixtures::Todo.done is bool, not "yes" (String))) do
        query.where(done: true).or(done: 'yes')
      end
    end

    it 'refuses nothing to or with' do
      assert_raises_with_message(
        ArgumentError,
        'TablesFixtures::Todo has nothing to or with. Give or conditions or SQL.'
      ) do
        query.where(done: true).or
      end
    end

    it "matches the conditions before it, or the ones it's given" do
      assert_equal empty.shown(%(#{select} WHERE "done" = ? OR "priority" = ?), [false, 'high']),
                   query.where(done: false).or(priority: :high).to_sql
    end

    it 'is grouped in parentheses by a later where' do
      assert_equal empty.shown(
        %(#{select} WHERE (("done" = ? AND "list_id" = ?) OR "priority" = ?) AND "title" = ?),
        [false, 3, 'high', 'Buy milk']
      ),
                   query.where(done: false).where(list_id: 3).or(priority: :high).where(title: 'Buy milk').to_sql
    end

    describe 'with numbered placeholders' do
      let(:adapter) { numbered }

      it 'numbers placeholders across both sides' do
        assert_equal [%(#{select} WHERE ("done" = $1 OR (title = $2)) AND "list_id" = $3),
                      [adapter.encode(false), 'Buy milk', 3]],
                     query.where(done: false).or('title = ?', 'Buy milk').where(list_id: 3).to_sql
      end
    end

    it 'takes SQL' do
      assert_equal empty.shown(%(#{select} WHERE "done" = ? OR (title LIKE ?)), [false, '%milk%']),
                   query.where(done: false).or('title LIKE ?', '%milk%').to_sql
    end

    it 'takes an expression' do
      assert_equal empty.shown(%(#{select} WHERE "done" = ? OR "todos"."id" = ?), [true, 1]),
                   query.where(done: true).or(todo[:id].eq(1)).to_sql
    end

    it 'returns the rows that match either' do
      insert(milk, eggs, eggs.with(id: 3, title: 'Buy bread', priority: :low))

      assert_equal [milk, eggs], query.where(done: false).or(priority: :normal).run
    end
  end

  describe '#order' do
    it "refuses a column the table doesn't have" do
      assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo has no column titel. Did you mean title?') do
        query.order(titel: :desc)
      end
    end

    it 'refuses a direction other than :asc or :desc, since the direction is written into the SQL' do
      assert_raises_with_message(ArgumentError, "TablesFixtures::Todo can't order title by :up, only :asc or :desc") do
        query.order(title: :up)
      end
    end

    it 'orders by a column ascending, or in the direction given' do
      assert_equal [%(#{select} ORDER BY "title" ASC, "created_at" DESC), []],
                   query.order(:title, created_at: :desc).to_sql
    end

    it 'orders by expressions beside columns, ascending unless they say desc' do
      assert_equal [%(#{select} ORDER BY "todos"."due_on" ASC, "id" ASC, "todos"."title" DESC, "done" DESC), []],
                   query.order(todo[:due_on], :id, todo[:title].desc, done: :desc).to_sql
    end

    it 'orders by an aggregate' do
      insert(milk.with(list_id: 1), milk.with(id: 3, list_id: 2), milk.with(id: 4, list_id: 2))
      rows = query.where(done: false).group(:list_id).order(todo[:id].count.desc)
                  .select(TablesFixtures::OpenCount, open: todo[:id].count).run

      assert_equal [2, 1], rows.map(&:list_id)
    end

    it "orders by a joined table's column" do
      connection.execute("INSERT INTO lists (id, name) VALUES (1, 'Work'), (2, 'Home')")
      insert(milk.with(list_id: 1), eggs.with(list_id: 2))

      assert_equal [2, 1], query.join(list, list_id: :id).order(list[:name]).run.map(&:id)
    end

    it 'appends to the order so far' do
      assert_equal [%(#{select} ORDER BY "done" DESC, "title" ASC), []], query.order(done: :desc).order(:title).to_sql
    end

    it 'orders a BigDecimal column by value, across 9 and 10' do
      assert_equal [[%(#{select_products} ORDER BY "price" DESC), []], [100, 10.5, 9, 2]],
                   [products.order(price: :desc).to_sql, products.order(price: :desc).run.map(&:price)]
    end

    it 'orders a bytes column byte by byte' do
      assert_equal [2, 4, 3, 5, 1], uploads.order(:content).run.map(&:id)
    end
  end

  describe '#having' do
    it "refuses a column the table doesn't have" do
      assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo has no column dnoe. Did you mean done?') do
        query.having(dnoe: false)
      end
    end

    it "refuses a value its column's type doesn't take" do
      assert_raises_with_message(ArgumentError, %(TablesFixtures::Todo.done is bool, not "yes" (String))) do
        query.having(done: 'yes')
      end
    end

    it 'returns a new frozen query' do
      assert_predicate query.having(done: false), :frozen?
    end

    it 'leaves the query it started from as it was' do
      query.having(done: false)

      assert_equal [select, []], query.to_sql
    end

    it 'joins its conditions with AND, after the groups and before the order' do
      sql = %(#{select} GROUP BY "done" HAVING count("todos"."id") > ? ORDER BY "done" ASC)

      assert_equal empty.shown(sql, [1]), query.group(:done).having(todo[:id].count.gt(1)).order(:done).to_sql
    end

    it 'takes keyword conditions' do
      sql = %(#{select} GROUP BY "done" HAVING "done" = ?)

      assert_equal empty.shown(sql, [false]), query.group(:done).having(done: false).to_sql
    end

    it 'takes SQL with bound values' do
      sql = %(#{select} GROUP BY "done" HAVING (count(*) > ?))

      assert_equal empty.shown(sql, [5]), query.group(:done).having('count(*) > ?', 5).to_sql
    end

    it 'keeps only the groups the conditions match' do
      insert(milk.with(list_id: 1), eggs.with(list_id: 1), milk.with(id: 3, list_id: 1), milk.with(id: 4, list_id: 2))
      rows = query.where(done: false).group(:list_id).having(todo[:id].count.gt(1))
                  .select(TablesFixtures::OpenCount, open: todo[:id].count).run

      assert_equal([[1, 2]], rows.map { |row| [row.list_id, Integer(row.open)] })
    end

    it 'groups, filters and orders by the same expression with a bound value' do
      insert(milk, eggs)
      projected = query.group(done_expression).having(done_expression).order(done_expression)
                       .select(ClausesFixtures::Flagged, flag: done_expression)

      assert_equal [ClausesFixtures::Flagged.new(flag: true)], projected.run
    end

    it 'compares a decimal sum in the decimal collation' do
      total = adapter.collate_decimal(adapter.decimal_sum(%("products"."price")))
      summed = products.where(price: 10..).group(product[:discount])
                       .having(product[:price].sum.gt(BigDecimal(9)))
                       .select(ClausesFixtures::Spent, total: product[:price].sum)
      sql = %(SELECT #{total} AS "total" FROM "products" WHERE "price" >= ? ) +
            %(GROUP BY "products"."discount" HAVING #{total} > ?)

      assert_equal [empty.shown(sql, [BigDecimal(10), BigDecimal(9)]),
                    [ClausesFixtures::Spent.new(total: BigDecimal('110.5'))]],
                   [summed.to_sql, summed.run]
    end

    describe 'with an adapter whose placeholders are not numbered' do
      let(:adapter) do
        plain = empty.adapter
        Module.new do
          extend plain

          def self.numbered_placeholders? = false
        end
      end

      it 'gives each occurrence its own placeholder and binding' do
        sql = %(#{select} GROUP BY ("todos"."done" = ?) HAVING "todos"."done" = ?)

        assert_equal empty.shown(sql, [true, true]), query.group(done_expression).having(done_expression).to_sql
      end
    end

    describe 'with numbered placeholders' do
      let(:adapter) { numbered }

      it 'shares a grouped expression nested inside a selected one' do
        grouping = Skyward.fragment('coalesce(?, ?)', todo[:title], 'x')
        nested = Skyward.fragment('upper(?)', grouping)
        projected = query.group(grouping).select(ClausesFixtures::Uppered, title: nested, count: todo[:id].count)
        sql = [
          %(SELECT (upper((coalesce("todos"."title", $1)))) AS "title",),
          %(count("todos"."id") AS "count" FROM "todos"),
          %(GROUP BY (coalesce("todos"."title", $1)))
        ].join(' ')

        assert_equal [sql, ['x']], projected.to_sql
      end

      it 'gives a selected expression that is not grouped its own placeholder in having' do
        compared = todo[:id].count.gt(3)
        projected = query.group(:list_id).select(ClausesFixtures::Flagged, flag: compared).having(compared)
        sql = %(SELECT (count("todos"."id") > $1) AS "flag" FROM "todos" ) +
              %(GROUP BY "list_id" HAVING count("todos"."id") > $2)

        assert_equal [sql, [3, 3]], projected.to_sql
      end

      it 'reuses one placeholder for the same bound expression in select, group, having and order' do
        projected = query.group(done_expression).having(done_expression).order(done_expression)
                         .select(ClausesFixtures::Flagged, flag: done_expression)
        sql = [
          %(SELECT ("todos"."done" = $1) AS "flag" FROM "todos"),
          %(GROUP BY ("todos"."done" = $1)),
          %(HAVING "todos"."done" = $1),
          %(ORDER BY ("todos"."done" = $1) ASC)
        ].join(' ')

        assert_equal [sql, [adapter.encode(true)]], projected.to_sql
      end

      it 'numbers select, where, group, having and order values in SQL order' do
        today = Date.new(2026, 10, 18)
        sql = [
          %(#{select} WHERE "done" = $1),
          %(GROUP BY ("todos"."due_on" < $2)),
          %(HAVING count("todos"."id") > $3),
          %(ORDER BY ("todos"."title" = $4) ASC)
        ].join(' ')
        binds = [adapter.encode(false), adapter.encode(today), 1, 'Buy milk']

        assert_equal [sql, binds],
                     query.where(done: false).group(todo[:due_on].lt(today)).having(todo[:id].count.gt(1))
                          .order(todo[:title].eq('Buy milk')).to_sql
      end
    end
  end

  describe '#group' do
    it "refuses a column the table doesn't have" do
      assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo has no column lsit_id. Did you mean list_id?') do
        query.group(:lsit_id)
      end
    end

    it 'refuses something that is neither a column nor an expression' do
      assert_raises_with_message(
        ArgumentError,
        "TablesFixtures::Todo can't group by 1, only columns or expressions"
      ) do
        query.group(:list_id, 1)
      end
    end

    it 'groups by the columns, appending to the groups so far' do
      assert_equal [%(#{select} GROUP BY "list_id", "done"), []], query.group(:list_id).group(:done).to_sql
    end

    it 'groups by expressions beside columns, appending to the groups so far' do
      assert_equal [%(#{select} GROUP BY "list_id", "todos"."done", "todos"."priority"), []],
                   query.group(:list_id, todo[:done]).group(todo[:priority]).to_sql
    end

    it "groups by a joined table's column" do
      connection.execute("INSERT INTO lists (id, name) VALUES (1, 'Home'), (2, 'Work')")
      insert(milk.with(list_id: 1), eggs.with(list_id: 1, done: true), milk.with(id: 3, list_id: 2))
      projected = query.join(list, list_id: :id).where(done: false).group(list[:name])
                       .select(ClausesFixtures::ListOpen, name: list[:name], open: todo[:id].count)
                       .order(list[:name])
      sql = [
        %(SELECT "lists"."name" AS "name", count("todos"."id") AS "open" FROM "todos"),
        %(JOIN "lists" ON "todos"."list_id" = "lists"."id"),
        %(WHERE "todos"."done" = ?),
        %(GROUP BY "lists"."name" ORDER BY "lists"."name" ASC)
      ].join(' ')
      rows = [
        ClausesFixtures::ListOpen.new(name: 'Home', open: 1),
        ClausesFixtures::ListOpen.new(name: 'Work', open: 1)
      ]

      assert_equal [empty.shown(sql, [false]), rows], [projected.to_sql, projected.run]
    end

    describe 'grouping by a selected expression with a bound value' do
      it 'groups by the expression itself' do
        projected = query.group(todo[:done], done_expression).select(ClausesFixtures::Flaggable, flag: done_expression)
        insert(milk, eggs, eggs.with(id: 3, done: false))
        rows = projected.run.map { |row| [row.done, row.flag] }.sort_by { |row| row[0] ? 1 : 0 }

        assert_equal [[false, false], [true, true]], rows
      end

      describe 'with numbered placeholders' do
        let(:adapter) { numbered }

        it 'writes the selected grouped expression with the same placeholder in both clauses' do
          projected = query.group(todo[:done], done_expression).select(
            ClausesFixtures::Flaggable,
            flag: done_expression
          )
          sql = %(SELECT "done", ("todos"."done" = $1) AS "flag" FROM "todos" ) +
                %(GROUP BY "todos"."done", ("todos"."done" = $1))

          assert_equal [sql, [adapter.encode(true)]], projected.to_sql
        end
      end
    end
  end

  describe '#limit' do
    it 'limits the rows with LIMIT, bound as a parameter' do
      assert_equal empty.shown(%(#{select} LIMIT ?), [20]), query.limit(20).to_sql
    end

    it 'returns at most that many rows' do
      insert(milk, eggs)

      assert_equal [milk], query.order(:id).limit(1).run
    end

    it 'replaces an earlier limit' do
      assert_equal empty.shown(%(#{select} LIMIT ?), [20]), query.limit(5).limit(20).to_sql
    end

    it 'refuses a negative count' do
      assert_raises_with_message(
        ArgumentError,
        "TablesFixtures::Todo can't limit by -1, only by a non-negative Integer"
      ) do
        query.limit(-1)
      end
    end

    it 'refuses anything but an Integer' do
      assert_raises_with_message(
        ArgumentError,
        "TablesFixtures::Todo can't limit by 2.5, only by a non-negative Integer"
      ) do
        query.limit(2.5)
      end
    end
  end

  describe '#offset' do
    it "skips rows with OFFSET, bound as a parameter after the adapter's clause for no limit" do
      assert_equal empty.shown([select, adapter.unlimited, 'OFFSET ?'].compact.join(' '), [40]), query.offset(40).to_sql
    end

    it 'returns the rows after those it skips' do
      insert(milk, eggs)

      assert_equal [eggs], query.order(:id).offset(1).run
    end

    describe 'with an adapter that takes an OFFSET alone' do
      let(:adapter) { offset_alone }

      it 'has no LIMIT before it' do
        assert_equal empty.shown(%(#{select} OFFSET ?), [40]), query.offset(40).to_sql
      end
    end

    describe 'with numbered placeholders' do
      let(:adapter) { numbered }

      it 'follows the limit, numbering both after the conditions' do
        assert_equal [%(#{select} WHERE "done" = $1 ORDER BY "id" ASC LIMIT $2 OFFSET $3),
                      [adapter.encode(false), 20, 40]],
                     query.where(done: false).order(:id).limit(20).offset(40).to_sql
      end
    end

    it 'gives every page of a query the same SQL' do
      page = query.order(:id).limit(20)

      assert_equal page.offset(0).to_sql.first, page.offset(40).to_sql.first
    end

    it 'returns the page asked for' do
      insert(*(1..7).map { |id| milk.with(id:) })

      assert_equal [5, 6], query.order(:id).limit(2).offset(4).run.map(&:id)
    end

    it 'replaces an earlier offset' do
      assert_equal empty.shown([select, adapter.unlimited, 'OFFSET ?'].compact.join(' '), [40]),
                   query.offset(20).offset(40).to_sql
    end

    it 'refuses a negative count' do
      assert_raises_with_message(
        ArgumentError,
        "TablesFixtures::Todo can't offset by -1, only by a non-negative Integer"
      ) do
        query.offset(-1)
      end
    end
  end

  describe '#distinct' do
    title = TablesFixtures::TodoTitle

    it 'leaves the query it was called on as it was' do
      query.distinct

      assert_equal [select, []], query.to_sql
    end

    it 'reads each different row once' do
      insert(milk, eggs.with(title: 'Buy milk'))

      assert_equal 1, distinct_titles.run.size
    end

    it 'selects DISTINCT' do
      assert_equal [%(SELECT DISTINCT "id", "title" FROM "todos"), []], query.select(title).distinct.to_sql
    end

    it 'stays distinct through later clauses' do
      assert_includes query.distinct.where(done: true).to_sql.first, 'SELECT DISTINCT'
    end

    describe 'ordered by an expression with a bound value, with numbered placeholders' do
      let(:adapter) { numbered }

      it 'gives the order the placeholder the select has' do
        shifted = Skyward.fragment('id + ?', 1)
        ordered = query.select(TablesFixtures::TodoId, id: shifted).distinct.order(shifted)

        assert_equal [%(SELECT DISTINCT (id + $1) AS "id" FROM "todos" ORDER BY (id + $1) ASC), [1]], ordered.to_sql
      end
    end
  end

  describe '#with' do
    todo_id = TablesFixtures::TodoId

    it "refuses anything that isn't a named query" do
      expected = 'TablesFixtures::Todo with takes named queries, such as select(...).as(:name), ' \
                 'not a Skyward::ORM::Query'

      assert_raises_with_message(ArgumentError, expected) { query.with(query) }
    end

    it 'refuses two different queries by one name' do
      other = query.where(done: false).select(todo_id).as(:finished)

      assert_raises_with_message(
        ArgumentError,
        "TablesFixtures::Todo can't name two different queries :finished in with"
      ) do
        query.with(done_ids, other)
      end
    end

    it 'declares a query once, however often it is given' do
      assert_equal 1, query.with(done_ids).with(done_ids).to_sql.first.scan('"finished" AS').size
    end

    it "writes the query in a WITH clause, binding its values before the query's own" do
      cte = 'WITH "finished" AS (SELECT "id" FROM "todos" WHERE "done" = ?)'
      sql = %(#{cte} #{select} WHERE "id" IN (SELECT "id" FROM "finished") AND "title" = ?)

      assert_equal empty.shown(sql, [true, 'Buy eggs']),
                   query.with(done_ids).where(id: done_ids.all.select(todo_id), title: 'Buy eggs').to_sql
    end

    it 'reads the rows through the clause' do
      insert(milk, eggs)

      assert_equal [eggs], query.with(done_ids).where(id: done_ids.all.select(todo_id)).run
    end

    it 'counts through the clause' do
      insert(milk, eggs)
      finished = query.with(done_ids).join(done_ids, id: :id)

      assert_equal [1, 1], [finished.count, finished.group(:done).count]
    end

    it 'takes the clause into a subquery' do
      insert(milk, eggs)

      assert_equal [eggs], query.where(id: done_ids.with(done_ids).select(todo_id)).run
    end

    describe 'with numbered placeholders' do
      let(:adapter) { numbered }

      it 'numbers the values of the WITH clause first' do
        sql = %(WITH "finished" AS (SELECT "id" FROM "todos" WHERE "done" = $1) #{select} WHERE "title" = $2)

        assert_equal [sql, [adapter.encode(true), 'Buy eggs']], query.where(title: 'Buy eggs').with(done_ids).to_sql
      end
    end
  end

  describe '#merge' do
    title = TablesFixtures::TodoTitle
    open_count = TablesFixtures::OpenCount

    it 'refuses a projection, whose row class would have nowhere to go' do
      expected = "TablesFixtures::Todo can't merge a projection, whose row class and expressions would have " \
                 'nowhere to go. Merge the query before its select.'

      assert_raises_with_message(ArgumentError, expected) { query.merge(query.select(title)) }
    end

    it "refuses anything that isn't a query" do
      assert_raises_with_message(ArgumentError, "TablesFixtures::Todo can't merge :open, which isn't a query") do
        query.merge(:open)
      end
    end

    it 'refuses a query of a different table class, naming both' do
      assert_raises_with_message(
        ArgumentError,
        "TablesFixtures::Todo can't merge a query of TablesFixtures::List, a different table class"
      ) do
        query.merge(Skyward::ORM::Query.new(TestDatabase.source(list), session))
      end
    end

    it 'refuses a query of a different query by the same name' do
      done, open = [true, false].map { |value| query.where(done: value).select(title).as(:titles) }

      assert_raises_with_message(
        ArgumentError,
        "Query :titles can't merge a query of a different query by the same name"
      ) do
        done.all.merge(open.all)
      end
    end

    it 'stays distinct when only the query merged into is' do
      assert_includes query.distinct.merge(query).to_sql.first, 'SELECT DISTINCT'
    end

    it "takes the other's distinct and its WITH queries" do
      titles = query.select(title).as(:titles)
      merged = query.merge(query.with(titles).distinct)

      assert_equal query.with(titles).distinct.to_sql, merged.to_sql
    end

    describe 'into a query with another table alias' do
      let(:aliased) { Skyward::ORM::Query.new(TestDatabase.source(todo, alias_name: :other), session) }
      let(:refusal) do
        "TablesFixtures::Todo can't merge a query that names TablesFixtures::Todo.%s into one with a different " \
          'table alias, since it would mean other rows. Use column names, such as where(done: false), or the same alias'
      end

      it "refuses one that names its own table's column" do
        assert_raises_with_message(ArgumentError, format(refusal, 'done')) do
          aliased.merge(query.where(todo[:done].eq(false)))
        end
      end

      it 'refuses one that joins on columns' do
        assert_raises_with_message(ArgumentError, format(refusal, 'list_id')) do
          aliased.merge(query.join(list, list_id: :id))
        end
      end

      it 'refuses one whose subquery reads its own table' do
        subquery = lists.where(list[:id].eq(todo[:list_id])).exists

        assert_raises_with_message(ArgumentError, format(refusal, 'list_id')) { aliased.merge(query.where(subquery)) }
      end

      it "takes one that names a joined table's column" do
        sql = %(FROM "todos" AS "other" JOIN "lists" ON "other"."list_id" = "lists"."id" WHERE "lists"."name" = ?)

        assert_equal empty.shown(sql, ['Home']).first,
                     aliased.join(list, list_id: :id).merge(query.where(list[:name].eq('Home'))).to_sql.first[/FROM.*/]
      end

      it 'takes one that names its own table under another alias' do
        second = Skyward::ORM::Tables::Alias.new(todo, :second, session:)
        joined_second = aliased.join(second, second[:id].eq(1))

        assert_match(/"second"\."done" = /, joined_second.merge(query.where(second[:done].eq(false))).to_sql.first)
      end

      it 'takes conditions given by column name, which follow the alias' do
        sql = %(#{select} AS "other" WHERE "done" = ?)

        assert_equal empty.shown(sql, [false]), aliased.merge(query.where(done: false)).to_sql
      end
    end

    it 'returns a new frozen query, leaving both it was made from as they were' do
      other = query.where(done: false)
      merged = query.merge(other)

      assert_equal [true, [select, []], empty.shown(%(#{select} WHERE "done" = ?), [false])],
                   [merged.frozen?, query.to_sql, other.to_sql]
    end

    it "runs the README's Todo.where(list_id: 3).merge(Todo.open)" do
      insert(milk.with(list_id: 3), eggs.with(list_id: 3), milk.with(id: 3, list_id: 4))
      merged = query.where(list_id: 3).merge(query.where(done: false).order(created_at: :desc))

      assert_equal [empty.shown(%(#{select} WHERE "list_id" = ? AND "done" = ? ORDER BY "created_at" DESC), [3, false]),
                    [milk.with(list_id: 3)]],
                   [merged.to_sql, merged.run]
    end

    it 'keeps a projection one, with its row class and expressions' do
      merged = query.select(open_count, open: 'count(*)').merge(query.where(done: false).group(:list_id))
      sql = %(SELECT "list_id", count(*) AS "open" FROM "todos" WHERE "done" = ? GROUP BY "list_id")

      assert_equal [Skyward::ORM::Projection, empty.shown(sql, [false])], [merged.class, merged.to_sql]
    end

    it "adds the other's joins after its own, qualifying the other's columns" do
      merged = query.join(list, list_id: :id).merge(query.join(notes, id: :id).where(done: false).order(:title))
      notes_join = %(JOIN "notes" ON "todos"."id" = "notes"."id")
      sql = %(#{joined} #{notes_join} WHERE "todos"."done" = ? ORDER BY "todos"."title" ASC)

      assert_equal empty.shown(sql, [false]), merged.to_sql
    end

    it 'keeps a join both have once' do
      assert_equal [joined, []], query.join(list, list_id: :id).merge(query.join(list, list_id: :id)).to_sql
    end

    it 'keeps a join on the same expression once' do
      same = query.join(list, on_list).merge(query.join(list, on_list))

      assert_equal [joined, []], same.to_sql
    end

    it 'keeps a join by columns and the same condition once' do
      same = query.join(list, list_id: :id).merge(query.join(list, on_list))

      assert_equal [joined, []], same.to_sql
    end

    it 'keeps the same columns joined in another order once' do
      same = query.join(list, list_id: :id, title: :name).merge(query.join(list, title: :name, list_id: :id))

      assert_equal [%(#{joined} AND "todos"."title" = "lists"."name"), []], same.to_sql
    end

    describe 'a different join of a table already in the query' do
      different = "TablesFixtures::Todo can't merge a different join of TablesFixtures::List, " \
                  'since lists is already in the query'

      it 'refuses one of another kind' do
        assert_raises_with_message(ArgumentError, different) do
          query.join(list, list_id: :id).merge(query.left_join(list, list_id: :id))
        end
      end

      it 'refuses one on other columns' do
        assert_raises_with_message(ArgumentError, different) do
          query.join(list, list_id: :id).merge(query.join(list, title: :name))
        end
      end

      it 'refuses one on another expression' do
        assert_raises_with_message(ArgumentError, different) do
          query.join(list, on_list).merge(query.join(list, list[:name].eq('Home')))
        end
      end
    end

    it "joins the other's conditions with AND, after its own" do
      assert_equal empty.shown(%(#{select} WHERE "list_id" = ? AND NOT ("done" = ?)), [3, true]),
                   query.where(list_id: 3).merge(query.exclude(done: true)).to_sql
    end

    it 'groups an or on either side in parentheses' do
      merged = [
        query.where(list_id: 3).merge(query.where(done: false).or(priority: :high)),
        query.where(done: false).or(priority: :high).merge(query.where(list_id: 3))
      ]

      expected = [
        empty.shown(%(#{select} WHERE "list_id" = ? AND ("done" = ? OR "priority" = ?)), [3, false, 'high']),
        empty.shown(%(#{select} WHERE ("done" = ? OR "priority" = ?) AND "list_id" = ?), [false, 'high', 3])
      ]

      assert_equal expected, merged.map(&:to_sql)
    end

    it 'is grouped in parentheses by a later or, which joins to everything before it' do
      assert_equal empty.shown(%(#{select} WHERE ("list_id" = ? AND "done" = ?) OR "priority" = ?), [3, false, 'high']),
                   query.where(list_id: 3).merge(query.where(done: false)).or(priority: :high).to_sql
    end

    describe 'with numbered placeholders' do
      let(:adapter) { numbered }

      it 'numbers the SQL strings on both sides in order' do
        merged = query.where('title = ?', 'Buy milk').merge(query.where(done: false).where('priority = ?', 'high'))

        assert_equal [%(#{select} WHERE (title = $1) AND "done" = $2 AND (priority = $3)),
                      ['Buy milk', adapter.encode(false), 'high']],
                     merged.to_sql
      end
    end

    it "appends the other's order and group to its own" do
      assert_equal [%(#{select} GROUP BY "list_id", "done" ORDER BY "title" ASC, "created_at" DESC), []],
                   query.order(:title).group(:list_id).merge(query.order(created_at: :desc).group(:done)).to_sql
    end

    it "combines the other's having with its own, joined with AND" do
      merged = query.group(:done).having(todo[:id].count.gt(1)).merge(query.having(todo[:id].count.lt(5)))
      sql = %(#{select} GROUP BY "done" HAVING count("todos"."id") > ? AND count("todos"."id") < ?)

      assert_equal empty.shown(sql, [1, 5]), merged.to_sql
    end

    it "takes the other's limit and offset when it has them, and keeps its own otherwise" do
      page = query.limit(5).offset(10)

      assert_equal [empty.shown(%(#{select} LIMIT ? OFFSET ?), [20, 10]),
                    empty.shown(%(#{select} LIMIT ? OFFSET ?), [5, 40])],
                   [page.merge(query.limit(20)).to_sql, page.merge(query.offset(40)).to_sql]
    end
  end

  describe '#select' do
    title = TablesFixtures::TodoTitle
    open_count = TablesFixtures::OpenCount

    it "refuses an expression for a name that isn't a member" do
      assert_raises_with_message(
        ArgumentError,
        'TablesFixtures::TodoTitle has no field total to take an expression'
      ) do
        query.select(title, total: 'count(*)')
      end
    end

    it "refuses a member that's neither a column nor given an expression" do
      assert_raises_with_message(
        ArgumentError,
        'TablesFixtures::Todo has no column open, so TablesFixtures::OpenCount needs an expression for it'
      ) do
        query.select(open_count)
      end
    end

    it 'returns a new frozen query, leaving the one it started from as it was' do
      assert_equal [true, [select, []]], [query.select(title).frozen?, query.to_sql]
    end

    it 'returns a projection, which every clause after it keeps' do
      projected = query.select(title)
      kept = [
        projected.join(list, list_id: :id),
        projected.left_join(list, list_id: :id),
        projected.where(id: 1).exclude(done: true).or(id: 2).order(:id).group(:id).having(done: false)
                 .limit(1).offset(1)
      ]

      assert_equal [Skyward::ORM::Projection] * 4, [projected, *kept].map(&:class)
    end

    it "selects the README's TodoTitle from the same-named columns" do
      insert(milk, eggs)
      titles = query.where(done: false).select(title)
      expected = [empty.shown(%(SELECT "id", "title" FROM "todos" WHERE "done" = ?), [false]),
                  [title.new(id: 1, title: 'Buy milk')]]

      assert_equal expected, [titles.to_sql, titles.run]
    end

    it "selects the README's OpenCount, with an expression AS its member" do
      insert(milk.with(list_id: 1), eggs.with(list_id: 1), milk.with(id: 3, list_id: 2), milk.with(id: 4, list_id: 2))
      counts = query.where(done: false).group(:list_id).select(open_count, open: 'count(*)')
      driver_one, driver_two = connection.execute('SELECT 1, 2').fetch(0)
      expected = [
        empty.shown(%(SELECT "list_id", count(*) AS "open" FROM "todos" WHERE "done" = ? GROUP BY "list_id"), [false]),
        [open_count.new(list_id: 1, open: driver_one), open_count.new(list_id: 2, open: driver_two)]
      ]

      assert_equal expected, [counts.to_sql, counts.run.sort_by(&:list_id)]
    end

    describe "leaves naming the table's columns, not the row class's members" do
      let(:counts) { query.select(open_count, open: 'count(*)') }

      it 'to where' do
        assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo has no column open.') { counts.where(open: 1) }
      end

      it 'to order' do
        assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo has no column open.') { counts.order(:open) }
      end

      it 'to group' do
        assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo has no column open.') { counts.group(:open) }
      end
    end

    it 'selects count, sum, min and max aggregates' do
      totals = ClausesFixtures::Totals
      selected = products.select(
        totals,
        total: product[:price].sum,
        lowest: product[:price].min,
        highest: product[:price].max,
        count: product[:id].count
      )
      total = adapter.collate_decimal(adapter.decimal_sum(%("products"."price")))
      sql = [
        %(SELECT #{total} AS "total",),
        %(#{adapter.collate_decimal(%(min("products"."price")))} AS "lowest",),
        %(#{adapter.collate_decimal(%(max("products"."price")))} AS "highest",),
        %(count("products"."id") AS "count" FROM "products")
      ].join(' ')
      expected = totals.new(total: BigDecimal('121.5'), lowest: BigDecimal('2'), highest: BigDecimal('100'), count: 4)

      assert_equal [[sql, []], [expected]], [selected.to_sql, selected.run]
    end

    it 'selects an expression, with its values bound' do
      insert(milk, eggs)
      shouted = Skyward.fragment('? || ?', todo[:title], '!')

      assert_equal ['Buy milk!', 'Buy eggs!'],
                   query.order(:id).select(TablesFixtures::TodoTitle, title: shouted).run.map(&:title)
    end

    describe 'with numbered placeholders' do
      let(:adapter) { numbered }

      it "numbers every clause's values in the order the SQL has them, whatever order the expressions came in" do
        sql = 'SELECT (? || id) AS "id", (? || title) AS "title" FROM "todos" ' \
              'WHERE "done" = ? ORDER BY (coalesce("todos"."due_on", ?)) DESC LIMIT ? OFFSET ?'
        due = Skyward.fragment('coalesce(?, ?)', todo[:due_on], eggs.due_on)

        assert_equal empty.shown(sql, ['#', '- ', false, eggs.due_on, 5, 10]).then { |_, binds|
                       [sql.gsub('?').with_index(1) { |_, position| "$#{position}" }, binds]
                     },
                     query.limit(5).offset(10).order(due.desc).where(done: false).select(
                       TablesFixtures::TodoTitle,
                       title: Skyward.fragment('? || title', '- '),
                       id: Skyward.fragment('? || id', '#')
                     ).to_sql
      end
    end

    it 'keeps the clauses before it, and takes more after it' do
      projected = query.where(done: false).order(:id).limit(20).offset(40).select(title)
                       .where(title: 'Buy milk').order(created_at: :desc)
      expected = empty.shown(
        %(SELECT "id", "title" FROM "todos" WHERE "done" = ? AND "title" = ? ORDER BY "id" ASC, "created_at" DESC ) \
        'LIMIT ? OFFSET ?',
        [false, 'Buy milk', 20, 40]
      )

      assert_equal expected, projected.to_sql
    end

    it 'replaces the projection when called again' do
      assert_equal [%(SELECT "id", "title" FROM "todos"), []],
                   query.select(open_count, open: 'count(*)').select(title).to_sql
    end

    it "leaves where checking its values against the table's column types" do
      assert_raises_with_message(ArgumentError, %(TablesFixtures::Todo.done is bool, not "yes" (String))) do
        query.select(title).where(done: 'yes')
      end
    end

    it "decodes an expressed member as the expression, not as the column it's named like" do
      insert(milk.with(list_id: 1), milk.with(id: 3, list_id: 1))
      summary = ClausesFixtures::Done
      count = connection.execute('SELECT count(*) FROM todos').dig(0, 0)

      assert_equal [summary.new(done: count)],
                   query.where(done: false).group(:list_id).select(summary, done: 'count(*)').run
    end
  end

  describe '#run' do
    it 'returns the rows' do
      insert(milk, eggs)

      assert_equal [milk, eggs], query.run
    end

    it 'runs the query again for each call' do
      insert(milk)
      query.run
      insert(eggs)

      assert_equal [milk, eggs], query.run
    end

    it 'renders its SQL once for each shape' do
      query.where(id: 1).run
      query.where(id: 2).run

      assert_same sent.dig(0, 0), sent.dig(1, 0)
    end

    describe 'with the check on' do
      let(:check) { true }

      it 'checks its table class before running the query' do
        assert_raises(Skyward::ORM::SchemaMismatch) { Skyward::ORM::Query.new(TestDatabase.source(notes), session).run }
      end

      it 'checks each table class it joins before running the query' do
        assert_raises_with_message(Skyward::ORM::SchemaMismatch, /The database has no table notes\./) do
          Skyward::ORM::Query.new(TestDatabase.source(list), session).join(notes, id: :id).run
        end
      end
    end
  end

  describe '#first' do
    it 'adds no order to a named query' do
      named = query.select(TablesFixtures::TodoId).as(:ids)

      assert_equal(
        [empty.shown(%(SELECT "id" FROM (SELECT "id" FROM "todos") AS "ids" LIMIT ?), [1])],
        traced { named.all.first }
      )
    end

    it "adds no order to a distinct query that doesn't select the primary key" do
      assert_equal(
        [empty.shown(%(SELECT DISTINCT "title" FROM "todos" LIMIT ?), [1])],
        traced do
          distinct_titles.first
        end
      )
    end

    it 'adds no order to a distinct query that reads the primary key from an expression' do
      shifted = query.select(TablesFixtures::TodoId, id: todo[:list_id]).distinct

      refute_includes traced { shifted.first }.fetch(0).fetch(0), 'ORDER BY'
    end

    it "orders by the primary key a query that isn't distinct, even when it doesn't select it" do
      titles = query.select(Skyward.data { pick TablesFixtures::Todo, :title })

      assert_includes traced { titles.first }.fetch(0).fetch(0), 'ORDER BY "id" ASC'
    end

    it 'orders a distinct query by the primary key it selects' do
      assert_includes traced { query.distinct.first }.fetch(0).fetch(0), 'ORDER BY "id" ASC'
    end

    it "returns the first row in the query's order" do
      insert(milk, eggs)

      assert_equal eggs, query.order(:title).first
    end

    it 'runs with LIMIT 1' do
      insert(milk)

      assert_equal([empty.shown(%(#{select} ORDER BY "title" ASC LIMIT ?), [1])], traced { query.order(:title).first })
    end

    it "renders its SQL apart from the rows' of the same query" do
      query.where(done: false).run
      query.where(done: false).first

      assert_equal empty.shown(%(#{select} WHERE "done" = ? ORDER BY "id" ASC LIMIT ?), [false, 1]), sent.last
    end

    it 'orders by the primary key when nothing orders it, so both databases return the same row' do
      tag = Class.new(Skyward::ORM::Record) do
        table :tags
        primary_key :name
        field :name, :untyped, description: 'The name.'
        field :colour, :untyped, description: 'The colour.'
      end
      connection.execute('CREATE TABLE tags (name TEXT PRIMARY KEY, colour TEXT)')
      insert(tag.new(name: 'work', colour: 'blue'), tag.new(name: 'home', colour: 'green'))

      assert_equal tag.new(name: 'home', colour: 'green'),
                   Skyward::ORM::Query.new(TestDatabase.source(tag), session).first
    end

    it "keeps the offset, with a limit of 1 in place of the query's" do
      assert_equal(
        [empty.shown(%(#{select} ORDER BY "id" ASC LIMIT ? OFFSET ?), [1, 1])],
        traced { query.order(:id).limit(5).offset(1).first }
      )
    end

    it 'is nil when no row matches' do
      assert_nil query.first
    end
  end

  describe '#find_by' do
    it 'is the first row matching the conditions' do
      insert(milk, eggs)

      assert_equal eggs, query.find_by(done: true)
    end

    it "refuses a value its column's type doesn't take" do
      assert_raises_with_message(
        ArgumentError,
        'TablesFixtures::Todo.priority is :low | :normal | :high, not :urgent (Symbol)'
      ) do
        query.find_by(priority: :urgent)
      end
    end
  end

  describe '#count' do
    it 'counts the different rows of a distinct query' do
      insert(milk, eggs, eggs.with(id: 3))

      assert_equal 2, distinct_titles.count
    end

    it 'counts the rows that match, with COUNT(*)' do
      insert(milk, eggs)

      assert_equal 1, query.where(done: false).count
    end

    it 'leaves out the order, which PostgreSQL refuses beside COUNT(*)' do
      assert_equal(
        [empty.shown(%(SELECT COUNT(*) FROM "todos" WHERE "done" = ?), [false])],
        traced { query.where(done: false).order(:title).count }
      )
    end

    it 'renders its SQL once for each shape' do
      query.where(id: 1).count
      query.where(id: 2).count

      assert_same sent.dig(0, 0), sent.dig(1, 0)
    end

    it "renders its SQL apart from the rows' of the same query" do
      query.where(done: false).run
      query.where(done: false).count

      assert_equal empty.shown(%(SELECT COUNT(*) FROM "todos" WHERE "done" = ?), [false]), sent.last
    end

    it 'counts the groups of a grouped query' do
      insert(milk, eggs, eggs.with(id: 3, title: 'Buy bread'))

      assert_equal 2, query.group(:done).count
    end

    it 'counts only the groups a having leaves' do
      insert(milk, eggs, eggs.with(id: 3, done: false), eggs.with(id: 4, done: false))

      assert_equal 1, query.group(:done).having(todo[:id].count.gt(1)).count
    end

    it 'runs the having inside the subquery that counts groups' do
      sql = %(SELECT COUNT(*) FROM (SELECT 1 FROM "todos" GROUP BY "done" HAVING count("todos"."id") > ?) AS "counted")

      assert_equal([empty.shown(sql, [1])], traced { query.group(:done).having(todo[:id].count.gt(1)).count })
    end

    it 'counts an ungrouped having query as one group when it holds, and none when it fails' do
      insert(milk)
      sql = %(SELECT COUNT(*) FROM (SELECT COUNT(*) FROM "todos" HAVING count("todos"."id") > ?) AS "counted")

      counts = [0, 5].map { |count| query.having(todo[:id].count.gt(count)).count }
      last = traced { query.having(todo[:id].count.gt(0)).count }.last

      assert_equal [[1, 0], empty.shown(sql, [0])], [counts, last]
    end

    it 'counts a page through a subquery, without the order' do
      assert_equal(
        [empty.shown(%(SELECT COUNT(*) FROM (SELECT 1 FROM "todos" LIMIT ? OFFSET ?) AS "counted"), [2, 1])],
        traced { query.order(:title).limit(2).offset(1).count }
      )
    end

    it 'counts only the rows a limit leaves' do
      insert(milk, eggs, eggs.with(id: 3, title: 'Buy bread'))

      assert_equal 2, query.limit(2).count
    end

    it 'counts only the rows an offset leaves' do
      insert(milk, eggs, eggs.with(id: 3, title: 'Buy bread'))

      assert_equal 1, query.offset(2).count
    end

    describe 'with the check on' do
      let(:check) { true }

      it 'checks its table class before counting' do
        assert_raises(Skyward::ORM::SchemaMismatch) { Skyward::ORM::Query.new(TestDatabase.source(notes), session).count }
      end

      it 'checks each table class it joins before counting' do
        assert_raises_with_message(Skyward::ORM::SchemaMismatch, /The database has no table notes\./) do
          Skyward::ORM::Query.new(TestDatabase.source(list), session).join(notes, id: :id).count
        end
      end
    end
  end

  describe '#exists?' do
    it 'is true when a row matches' do
      insert(milk)

      assert_predicate query.where(done: false), :exists?
    end

    it 'is false when no row matches' do
      insert(milk)

      refute_predicate query.where(done: true), :exists?
    end

    it 'selects 1 with LIMIT 1, keeping the offset but not the order' do
      assert_equal(
        [empty.shown(%(SELECT 1 FROM "todos" WHERE "done" = ? LIMIT ? OFFSET ?), [false, 1, 1])],
        traced { query.where(done: false).order(:title).limit(5).offset(1).exists? }
      )
    end

    it 'asks whether an ungrouped having group passes, selecting COUNT(*)' do
      insert(milk)
      sql = %(SELECT COUNT(*) FROM "todos" HAVING count("todos"."id") > ? LIMIT ?)

      passed = [query.having(todo[:id].count.gt(0)).exists?, query.having(todo[:id].count.gt(5)).exists?]
      last = traced { query.having(todo[:id].count.gt(5)).exists? }.last

      assert_equal [[true, false], empty.shown(sql, [5, 1])], [passed, last]
    end

    it 'renders its SQL once for each shape' do
      query.where(id: 1).exists?
      query.where(id: 2).exists?

      assert_same sent.dig(0, 0), sent.dig(1, 0)
    end

    it "renders its SQL apart from the count's of the same query" do
      query.where(done: false).count
      query.where(done: false).exists?

      assert_equal empty.shown(%(SELECT 1 FROM "todos" WHERE "done" = ? LIMIT ?), [false, 1]), sent.last
    end

    it 'counts an offset of a distinct query in different rows' do
      insert(milk, eggs, eggs.with(id: 3))

      refute_predicate distinct_titles.offset(2), :exists?
    end

    it 'is false past the last row' do
      insert(milk)

      refute_predicate query.offset(1), :exists?
    end

    it 'is false for a limit of 0' do
      insert(milk)

      refute_predicate query.limit(0), :exists?
    end

    describe 'with the check on' do
      let(:check) { true }

      it 'checks its table class before running the query' do
        assert_raises(Skyward::ORM::SchemaMismatch) { Skyward::ORM::Query.new(TestDatabase.source(notes), session).exists? }
      end

      it 'checks each table class it joins before running the query' do
        assert_raises_with_message(Skyward::ORM::SchemaMismatch, /The database has no table notes\./) do
          Skyward::ORM::Query.new(TestDatabase.source(list), session).join(notes, id: :id).exists?
        end
      end
    end
  end

  describe 'a query as a value' do
    list_id = TablesFixtures::ListId
    list_name = TablesFixtures::ListName
    list_pair = TablesFixtures::ListPair
    todo_id = TablesFixtures::TodoId
    todo_due = TablesFixtures::TodoDue
    todo_done = TablesFixtures::TodoDone
    todo_count = TablesFixtures::TodoCount
    with_list = TablesFixtures::TodoWithList
    product_price = TablesFixtures::ProductPrice
    select_lists = %(SELECT "id", "name" FROM "lists")

    let(:home) { lists.where(name: 'Home').select(list_id) }
    let(:home_row) { list.new(id: 1, name: 'Home') }
    let(:work_row) { list.new(id: 2, name: 'Work') }
    let(:done_query) { query.where(id: 1).select(todo_done) }
    let(:renamed) { Skyward::ORM::Query.new(TestDatabase.source(todo, alias_name: :t), session) }
    let(:other) { Skyward::ORM::Query.new(TestDatabase.source(todo, alias_name: :other), session) }
    let(:other_table) { Skyward::ORM::Tables::Alias.new(todo, :other) }

    describe 'with where' do
      it "refuses a column the table doesn't have" do
        assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo has no column dnoe. Did you mean done?') do
          query.where(dnoe: home)
        end
      end

      it "refuses a query that doesn't select a boolean as a condition" do
        assert_raises_with_message(
          ArgumentError,
          "An expression isn't a condition. Compare it with a value, such as with eq"
        ) do
          query.where(lists.select(list_id))
        end
      end

      it "refuses a query that doesn't select one column" do
        expected = 'TablesFixtures::List can\'t be a value, since it selects 2 columns, not one. ' \
                   'Select one column with select'

        assert_raises_with_message(ArgumentError, expected) { query.where(list_id: lists.select(list_pair)) }
      end

      it 'refuses values beside a query used as a condition' do
        assert_raises_with_message(
          ArgumentError,
          "TablesFixtures::Todo can't bind values beside an expression, which carries its own"
        ) do
          query.where(home, 1)
        end
      end

      it 'matches the column against the query with IN' do
        sql = %(#{select} WHERE "list_id" IN (SELECT "id" FROM "lists" WHERE "name" = ?))

        assert_equal empty.shown(sql, ['Home']), query.where(list_id: home).to_sql
      end

      it 'returns the rows whose column the query selects' do
        insert(home_row, work_row)
        insert(milk.with(list_id: 1), milk.with(id: 2, title: 'Buy eggs', list_id: 2))

        assert_equal [milk.with(list_id: 1)], query.where(list_id: home).run
      end

      it 'takes a query as a condition, selecting a boolean column' do
        given = done_query
        sql = %(#{select} WHERE (SELECT "done" FROM "todos" WHERE "id" = ?))
        done = milk.with(done: true)
        insert(done)

        assert_equal [empty.shown(sql, [1]), [done]], [query.where(given).to_sql, query.where(given).run]
      end

      describe 'with numbered placeholders' do
        let(:adapter) { numbered }

        it 'numbers the values of the query and the clauses around it in SQL order' do
          sql = "#{select} WHERE \"done\" = $1 AND \"list_id\" IN " \
                '(SELECT "id" FROM "lists" WHERE "name" = $2) AND "title" = $3'

          assert_equal [sql, [adapter.encode(false), 'Home', 'Buy milk']],
                       query.where(done: false).where(list_id: home).where(title: 'Buy milk').to_sql
        end

        it 'numbers the values of a query with its own limit' do
          latest = lists.where(name: 'Home').order(:id).limit(1).select(list_id)
          sql = "#{select} WHERE \"list_id\" IN " \
                '(SELECT "id" FROM "lists" WHERE "name" = $1 ORDER BY "id" ASC LIMIT $2)'

          assert_equal [sql, ['Home', 1]], query.where(list_id: latest).to_sql
        end
      end

      it 'binds the offset of a query' do
        sql = [select, 'WHERE "list_id" IN (SELECT "id" FROM "lists" ORDER BY "id" ASC',
               adapter.unlimited, 'OFFSET ?)'].compact.join(' ')

        assert_equal empty.shown(sql, [1]), query.where(list_id: lists.order(:id).offset(1).select(list_id)).to_sql
      end

      it 'renders the SQL once for each shape of a query' do
        first = query.where(list_id: lists.where(name: 'Home').select(list_id)).to_sql.first

        assert_same first, query.where(list_id: lists.where(name: 'Work').select(list_id)).to_sql.first
      end

      it 'renders the SQL again for a different shape of a query' do
        first = query.where(list_id: lists.where(name: 'Home').select(list_id)).to_sql.first

        refute_same first, query.where(list_id: lists.where(name: 'Home').order(:id).select(list_id)).to_sql.first
      end
    end

    describe 'with exclude' do
      it 'keeps the rows where the column is NULL, even when the query returns NULL' do
        later = eggs.with(id: 3, title: 'Buy bread', due_on: Date.new(2026, 10, 25))
        insert(milk, eggs, later)
        due = query.where(id: [1, 2]).select(todo_due)
        sql = %(#{select} WHERE NOT (("due_on" IN (SELECT "due_on" FROM "todos" WHERE "id" IN (?, ?))) IS TRUE))

        assert_equal [empty.shown(sql, [1, 2]), [milk, later]],
                     [query.exclude(due_on: due).to_sql, query.exclude(due_on: due).run]
      end
    end

    describe 'with or' do
      it 'takes a query as a value' do
        sql = %(#{select} WHERE "done" = ? OR "list_id" IN (SELECT "id" FROM "lists" WHERE "name" = ?))

        assert_equal empty.shown(sql, [false, 'Home']), query.where(done: false).or(list_id: home).to_sql
      end
    end

    describe 'with order' do
      it 'orders by a one-column query' do
        sql = %(#{select} ORDER BY (SELECT "id" FROM "lists" WHERE "name" = ?) ASC)

        assert_equal empty.shown(sql, ['Home']), query.order(home).to_sql
      end

      it 'orders by an ordering of a one-column query' do
        assert_equal Skyward::ORM::Queries::Terms::Ordering.new(term: home.term, direction: :desc), home.desc
      end
    end

    describe 'with select' do
      it 'selects a scalar query, correlated with the outer query' do
        name = lists.where(TablesFixtures::List[:id].eq(todo[:list_id])).select(list_name)
        sql = 'SELECT "id", "title", (SELECT "name" FROM "lists" WHERE "lists"."id" = "todos"."list_id") ' \
              'AS "list_name" FROM "todos" ORDER BY "id" ASC'

        assert_equal [sql, []], query.order(:id).select(with_list, list_name: name).to_sql
      end

      it 'selects a query that counts, with its expression' do
        total = query.select(todo_count, count: 'count(*)')
        sql = %(SELECT (SELECT count(*) FROM "todos") AS "count" FROM "todos" WHERE "done" = ?)

        assert_equal empty.shown(sql, [false]), query.where(done: false).select(todo_count, count: total).to_sql
      end

      it 'finds the rows a query selects, from a one-column query compared with a column' do
        insert(home_row, work_row)
        insert(milk.with(list_id: 1), milk.with(id: 2, title: 'Buy eggs', list_id: 2))
        mine = query.where(todo[:list_id].eq(home))

        assert_equal [milk.with(list_id: 1)], mine.run
      end
    end

    describe 'with a decimal query' do
      it 'matches a decimal column with IN a bare query' do
        sql = %(#{select_products} WHERE "price" IN (SELECT "price" FROM "products"))
        all = products.where(price: products.select(product_price))

        assert_equal [empty.shown(sql, []), [1, 2, 3, 4]], [all.to_sql, all.run.map(&:id).sort]
      end

      it 'compares its value with an Integer and a range by value' do
        inner = products.where(id: 1).select(product_price)

        assert_equal [[1, 2, 3, 4], [1, 2, 3, 4]],
                     [products.where(inner.gt(5)).run.map(&:id).sort,
                      products.where(inner.eq(5..20)).run.map(&:id).sort]
      end

      it 'compares two decimal queries by value' do
        one = products.where(id: 1).select(product_price)
        two = products.where(id: 2).select(product_price)

        assert_equal [1, 2, 3, 4], products.where(one.gt(two)).run.map(&:id).sort
      end

      it 'orders by a decimal query by value' do
        inner_table = Skyward::ORM::Tables::Alias.new(product, :inner, session:)
        price = Skyward::ORM::Query.new(TestDatabase.source(product, alias_name: :inner), session)
                                   .where(inner_table[:id].eq(product[:id])).select(product_price)

        assert_equal [4, 2, 1, 3], products.order(price).run.map(&:id)
      end
    end

    describe 'with grouping and join conditions' do
      let(:prefix) { Skyward.fragment('coalesce(?, ?)', todo[:title], '-') }

      before do
        insert(home_row, work_row)
        insert(milk.with(list_id: 1), eggs.with(list_id: 1), milk.with(id: 3, list_id: 2))
      end

      describe 'with numbered placeholders' do
        let(:adapter) { numbered }

        it "binds a grouped subquery's values, limit and offset with the query's own" do
          grouped = query.group(prefix).having(prefix.eq('Buy milk')).limit(5).offset(1)
                         .select(todo_id, id: todo[:id].max)
          sql, binds = query.where(title: 'Buy milk').where(id: grouped).to_sql

          assert_equal [%w[$1 $2 $3 $4 $5], 5], [sql.scan(/\$\d+/).uniq.sort, binds.size]
        end
      end

      it 'numbers a grouped subquery with a bound value after the values around it' do
        grouped = query.group(prefix).having(prefix.eq('Buy milk')).limit(5).select(todo_id, id: todo[:id].max)

        assert_equal [3], query.where(title: 'Buy milk').where(id: grouped).run.map(&:id)
      end

      it 'matches a subquery that only has a having' do
        counted = query.having(todo[:id].count.gt(2)).exists

        assert_equal [1, 2], lists.where(counted).order(:id).run.map(&:id)
      end

      it 'takes a query as a having condition' do
        done = query.where(id: 2).select(todo_done)
        grouped = query.group(:list_id).having(done).select(TablesFixtures::Progress, finished: '1 = 1')

        assert_equal 2, grouped.run.size
      end

      it 'takes an exists query in a join condition' do
        mine = query.where(todo[:list_id].eq(list[:id]), id: 3).exists
        joined_rows = query.join(list, todo[:list_id].eq(list[:id]).and(mine))

        assert_equal [3], joined_rows.run.map(&:id)
      end

      it 'joins by columns from an aliased base table' do
        assert_equal [1, 2, 3], renamed.join(list, list_id: :id).run.map(&:id).sort
      end
    end

    describe 'the query itself' do
      it 'is a scalar subquery compared with a value' do
        sql = %(#{select} WHERE (SELECT "id" FROM "lists" WHERE "name" = ?) = ?)

        assert_equal empty.shown(sql, ['Home', 1]), query.where(home.eq(1)).to_sql
      end

      { lt: '<', lte: '<=', gt: '>', gte: '>=' }.each do |name, operator|
        it "compares itself with #{operator}" do
          sql = %(#{select} WHERE (SELECT "id" FROM "lists" WHERE "name" = ?) #{operator} ?)

          assert_equal empty.shown(sql, ['Home', 2]), query.where(home.public_send(name, 2)).to_sql
        end
      end

      it 'can be anded with another condition' do
        combined = done_query.and(done_query.not)
        sql = "#{select} WHERE (SELECT \"done\" FROM \"todos\" WHERE \"id\" = ?) AND " \
              'NOT (((SELECT "done" FROM "todos" WHERE "id" = ?)) IS TRUE)'

        assert_equal empty.shown(sql, [1, 1]), query.where(combined).to_sql
      end

      it 'has the conditions of its scalar value' do
        assert_equal [done_query.term], done_query.conditions
      end
    end

    describe 'a fragment with a query in it' do
      it 'binds the query as a value' do
        sql = %(#{select} WHERE ((SELECT "id" FROM "lists" WHERE "name" = ?) IS NOT NULL))

        assert_equal empty.shown(sql, ['Home']), query.where('? IS NOT NULL', home).to_sql
      end

      it 'binds a query given to Skyward.fragment' do
        sql = %(#{select} WHERE ((SELECT "id" FROM "lists" WHERE "name" = ?) IS NOT NULL))

        assert_equal empty.shown(sql, ['Home']), query.where(Skyward.fragment('? IS NOT NULL', home)).to_sql
      end
    end

    describe 'an exists expression' do
      let(:open) { query.where(todo[:list_id].eq(list[:id]), done: false).exists }

      it 'ignores a projection\'s select expressions' do
        counted = query.where(done: false).select(todo_count, count: Skyward.fragment('count(*) + ?', 0)).exists
        sql = %(#{select_lists} WHERE EXISTS (SELECT 1 FROM "todos" WHERE "done" = ?))

        assert_equal empty.shown(sql, [false]), lists.where(counted).to_sql
      end

      it 'writes EXISTS with a correlated subquery' do
        sql = "#{select_lists} WHERE EXISTS (SELECT 1 FROM \"todos\" " \
              'WHERE "todos"."list_id" = "lists"."id" AND "done" = ?)'

        assert_equal empty.shown(sql, [false]), lists.where(open).to_sql
      end

      it 'returns the rows it has' do
        insert(home_row, work_row)
        insert(milk.with(list_id: 1), eggs.with(list_id: 2))

        assert_equal [list.new(id: 1, name: 'Home')], lists.where(open).run
      end

      it 'negates with NOT, keeping nothing it has' do
        insert(home_row, work_row)
        insert(milk.with(list_id: 1), eggs.with(list_id: 2))
        sql = "#{select_lists} WHERE NOT (EXISTS (SELECT 1 FROM \"todos\" " \
              'WHERE "todos"."list_id" = "lists"."id" AND "done" = ?))'

        assert_equal [empty.shown(sql, [false]), [list.new(id: 2, name: 'Work')]],
                     [lists.exclude(open).to_sql, lists.exclude(open).run]
      end

      it 'can be selected as a boolean member' do
        sql = 'SELECT "lists"."id" AS "list_id", (EXISTS (SELECT 1 FROM "todos" ' \
              'WHERE "todos"."list_id" = "lists"."id" AND "done" = ?)) AS "finished" FROM "lists"'

        assert_equal empty.shown(sql, [false]),
                     lists.select(TablesFixtures::Progress, list_id: list[:id], finished: open).to_sql
      end
    end

    describe 'a distinct query in exists' do
      it 'keeps what it selects' do
        assert_includes lists.where(distinct_titles.exists).to_sql.first,
                        'EXISTS (SELECT DISTINCT "title" FROM "todos")'
      end
    end

    describe 'a distinct query as a value' do
      it 'selects DISTINCT' do
        ids = query.select(todo_id).distinct

        assert_includes query.where(id: ids).to_sql.first, 'IN (SELECT DISTINCT "id" FROM "todos")'
      end
    end

    describe 'table aliases' do
      it 'refuses an alias of a class with no table' do
        expected = "TablesFixtures::Todo can't join TablesFixtures::Typed as :t, which isn't a table class"

        assert_raises_with_message(ArgumentError, expected) { query.join(TablesFixtures::Typed.as(:t), id: :integer) }
      end

      it 'refuses joining the same alias twice' do
        expected = "TablesFixtures::Todo can't join TablesFixtures::Todo as :other, since other is already in the query"

        assert_raises_with_message(ArgumentError, expected) do
          query.join(other_table, list_id: :id).join(other_table, id: :id)
        end
      end

      it 'refuses an alias that names a table already in the query' do
        expected = "TablesFixtures::Todo can't join TablesFixtures::Todo as :todos, since todos is already in the query"

        assert_raises_with_message(ArgumentError, expected) { query.join(Skyward::ORM::Tables::Alias.new(todo, :todos), list_id: :id) }
      end

      it 'refuses merging a different join whose alias names one already in the query' do
        expected = "TablesFixtures::Todo can't merge a different join of TablesFixtures::List, " \
                   'since lists is already in the query'

        assert_raises_with_message(ArgumentError, expected) do
          query.join(list, list_id: :id).merge(query.join(list.as(:lists), list_id: :id))
        end
      end

      it 'names an aliased base table and its columns' do
        sql = %(SELECT "id", "title" FROM "todos" AS "other" WHERE "other"."done" = ?)

        assert_equal empty.shown(sql, [true]),
                     other.select(TablesFixtures::TodoTitle).where(other_table[:done].eq(true)).to_sql
      end

      it 'leaves an aliased base table own columns unqualified when it has no joins' do
        sql = %(#{select.sub('FROM "todos"', 'FROM "todos" AS "other"')} WHERE "done" = ?)

        assert_equal empty.shown(sql, [true]), other.where(done: true).to_sql
      end

      it 'qualifies an aliased base table beside a join' do
        sql = 'SELECT "t"."id", "t"."list_id", "t"."title", "t"."priority", "t"."due_on", "t"."done", ' \
              '"t"."created_at" FROM "todos" AS "t" JOIN "lists" ON "t"."list_id" = "lists"."id" ' \
              'WHERE "t"."done" = ?'

        assert_equal empty.shown(sql, [false]), renamed.join(list, list_id: :id).where(done: false).to_sql
      end

      it 'joins the same table twice under an alias' do
        sql = 'SELECT "todos"."id", "todos"."list_id", "todos"."title", "todos"."priority", ' \
              '"todos"."due_on", "todos"."done", "todos"."created_at" ' \
              'FROM "todos" JOIN "todos" AS "other" ON "todos"."list_id" = "other"."id"'

        assert_equal [sql, []], query.join(other_table, list_id: :id).to_sql
      end

      it "reads the joined alias's columns through it" do
        sql = 'SELECT "todos"."id", "todos"."list_id", "todos"."title", "todos"."priority", ' \
              '"todos"."due_on", "todos"."done", "todos"."created_at" ' \
              'FROM "todos" JOIN "todos" AS "other" ON "todos"."list_id" = "other"."id" ' \
              'WHERE "other"."title" = ?'

        assert_equal empty.shown(sql, ['Buy milk']),
                     query.join(other_table, list_id: :id).where(other_table[:title].eq('Buy milk')).to_sql
      end

      it 'correlates a subquery over the same table under an alias' do
        subquery = other.where(other_table[:list_id].eq(todo[:list_id])).select(todo_id)
        sql = "#{select} WHERE \"id\" IN " \
              '(SELECT "id" FROM "todos" AS "other" WHERE "other"."list_id" = "todos"."list_id")'

        assert_equal [sql, []], query.where(id: subquery).to_sql
      end
    end
  end

  describe '#to_sql' do
    it 'shows the SQL and its binds without running it' do
      assert_empty(traced { query.where(done: false).to_sql })
    end

    it 'returns the same SQL for queries of one shape' do
      assert_same query.where(id: 1).to_sql.first, query.where(id: 2).to_sql.first
    end

    it 'returns the same SQL for an expression whatever its values' do
      first, second = [1, 2].map { |id| query.where(todo[:id].lt(id)).to_sql.first }

      assert_same first, second
    end

    it 'returns the SQL frozen' do
      assert_predicate query.where(id: 1).to_sql.first, :frozen?
    end

    describe "a count of ? that doesn't match an SQL string's values" do
      it 'refuses it' do
        assert_raises_with_message(ArgumentError, 'The SQL has 1 ?, each taking one value, but was given 0') do
          query.where('id = ?').to_sql
        end
      end

      it 'refuses it again on the next call' do
        begin
          query.where('id = ?').to_sql
        rescue ArgumentError
          nil
        end

        assert_raises_with_message(ArgumentError, 'The SQL has 1 ?, each taking one value, but was given 0') do
          query.where('id = ?').to_sql
        end
      end
    end

    describe 'after rendering a query of another shape' do
      today = Date.new(2026, 10, 18)
      later = Date.new(2026, 10, 25)

      def rendered(first, second)
        first.to_sql
        second.to_sql
      end

      it 'renders nil apart from a value' do
        assert_equal empty.shown(%(#{select} WHERE "due_on" IS NULL), []),
                     rendered(query.where(due_on: today), query.where(due_on: nil))
      end

      it 'renders an Array apart from one of another length' do
        assert_equal empty.shown(%(#{select} WHERE "id" IN (?, ?, ?)), [1, 2, 3]),
                     rendered(query.where(id: [1, 2]), query.where(id: [1, 2, 3]))
      end

      it "renders an Array holding nil apart from one of its length that doesn't" do
        assert_equal empty.shown(%(#{select} WHERE ("due_on" IN (?) OR "due_on" IS NULL)), [today]),
                     rendered(query.where(due_on: [today, later]), query.where(due_on: [today, nil]))
      end

      it 'renders an Array apart from one of its length holding nil more often' do
        assert_equal empty.shown(%(#{select} WHERE ("due_on" IN (?, ?) OR "due_on" IS NULL)), [today, later]),
                     rendered(query.where(due_on: [today, nil, nil]), query.where(due_on: [today, later, nil]))
      end

      it 'renders an operator apart from another' do
        assert_equal empty.shown(%(#{select} WHERE "id" <= ?), [1]),
                     rendered(query.where(id: 1..), query.where(id: ..1))
      end

      it 'renders an SQL string apart from another' do
        assert_equal empty.shown(%(#{select} WHERE (id > ?)), [1]),
                     rendered(query.where('id = ?', 1), query.where('id > ?', 1))
      end

      it 'renders a condition apart from its exclude' do
        assert_equal empty.shown(%(#{select} WHERE NOT ("done" = ?)), [true]),
                     rendered(query.where(done: true), query.exclude(done: true))
      end

      it 'renders conditions apart from the same ones nested in an or' do
        assert_equal empty.shown(%(#{select} WHERE ("done" = ? OR "id" = ?) AND "title" = ?), [true, 1, 'Buy milk']),
                     rendered(
                       query.where(done: true).where(id: 1).or(title: 'Buy milk'),
                       query.where(done: true).or(id: 1).where(title: 'Buy milk')
                     )
      end

      it 'renders a select expression apart from another' do
        assert_equal empty.shown(%(SELECT "id", lower(title) AS "title" FROM "todos"), []),
                     rendered(
                       query.select(TablesFixtures::TodoTitle, title: 'upper(title)'),
                       query.select(TablesFixtures::TodoTitle, title: 'lower(title)')
                     )
      end

      it 'renders an expression apart from another' do
        assert_equal empty.shown(%(#{select} WHERE "todos"."id" > ?), [1]),
                     rendered(query.where(todo[:id].lt(1)), query.where(todo[:id].gt(1)))
      end

      it 'renders an order by an expression apart from another' do
        assert_equal [%(#{select} ORDER BY "todos"."id" DESC), []],
                     rendered(query.order(todo[:id]), query.order(todo[:id].desc))
      end

      it 'renders a select expression apart from the same one for another member' do
        assert_equal empty.shown(%(SELECT "id", (1) AS "title" FROM "todos"), []),
                     rendered(
                       query.select(TablesFixtures::TodoTitle, id: Skyward.fragment('1')),
                       query.select(TablesFixtures::TodoTitle, title: Skyward.fragment('1'))
                     )
      end

      it 'renders a limit apart from none' do
        assert_equal empty.shown(%(#{select} LIMIT ?), [1]), rendered(query, query.limit(1))
      end

      it 'renders an offset apart from none' do
        assert_equal empty.shown([select, adapter.unlimited, 'OFFSET ?'].compact.join(' '), [1]),
                     rendered(query, query.offset(1))
      end
    end

    it 'quotes every identifier, so a column named order, group or user can be queried' do
      reserved = Class.new(Skyward::ORM::Record) do
        table :user
        field :order, :untyped, description: 'The order.'
        field :group, :untyped, description: 'The group.'
        field :user, :untyped, description: 'The user.'
      end
      connection.execute(%(CREATE TABLE "user" ("order" TEXT, "group" TEXT, "user" TEXT)))
      row = reserved.new(order: '1', group: 'staff', user: 'jake')
      insert(row, row.with(order: '2', user: 'sam'))

      assert_equal [row],
                   Skyward::ORM::Query.new(TestDatabase.source(reserved), session).where(user: 'jake').order(:order)
                                      .group(:order, :group, :user).run
    end
  end
end
