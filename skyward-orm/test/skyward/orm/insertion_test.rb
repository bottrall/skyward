# frozen_string_literal: true

require 'test_helper'
require_relative '../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Insertion do
  reader = Skyward::Core::Types::Reader.new(
    Skyward::Core::Signatures.load(File.expand_path('../../fixtures/tables/sig', __dir__)),
    refinements: Skyward::ORM::Tables::ColumnTypes::REFINEMENTS
  )
  todo = TablesFixtures::Todo
  title = TablesFixtures::TodoTitle
  violations = {
    unique: [
      Skyward::ORM::Violation.new(kind: :unique, constraint: 'todos_title_key', columns: [:title], message: nil),
      "INSERT INTO todos (list_id, title) VALUES (1, 'Buy milk')", :todos
    ],
    foreign_key: [
      Skyward::ORM::Violation.new(
        kind: :foreign_key, constraint: 'todos_list_id_fkey', columns: [:list_id], message: nil
      ),
      "INSERT INTO todos (list_id, title) VALUES (9, 'Buy eggs')", :todos
    ],
    not_null: [
      Skyward::ORM::Violation.new(kind: :not_null, constraint: nil, columns: [:body], message: nil),
      'INSERT INTO drafts (body) VALUES (NULL)', :drafts
    ],
    check: [
      Skyward::ORM::Violation.new(kind: :check, constraint: 'todos_title_check', columns: [:title], message: nil),
      "INSERT INTO todos (list_id, title) VALUES (1, '')", :todos
    ]
  }
  untyped_draft = Class.new(Skyward::ORM::Record) do
    table :drafts
    attr_reader :id, :body
  end
  breaking = {
    unique: [todo, { list_id: 1, title: 'Buy milk' }],
    foreign_key: [todo, { list_id: 9, title: 'Buy eggs' }],
    not_null: [untyped_draft, { body: nil }],
    check: [todo, { list_id: 1, title: '' }]
  }

  let(:check) { false }
  let(:recording) { TestDatabase::Recording }
  let(:session) { Skyward::ORM::Connection::Session.new }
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
      connection.execute("CREATE TABLE drafts (id #{empty.primary_key}, body TEXT NOT NULL)")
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
      connection.execute(
        "CREATE TABLE searches (id #{empty.primary_key}, title TEXT NOT NULL, " \
        'search TEXT NOT NULL GENERATED ALWAYS AS (lower(title)) STORED)'
      )
    end
  end
  let(:sent) { [] }
  let(:notes) do
    Class.new(Skyward::ORM::Record) do
      table :notes
      attr_reader :id
    end
  end
  let(:do_nothing) { Skyward::ORM::Statements.do_nothing(todo, [:title]) }
  let(:do_update) { Skyward::ORM::Statements.do_update(todo, [:title], [:done]) }

  def traced
    yield
    sent
  end

  before do
    session.connect(
      Skyward::ORM::Database.new(
        empty.adapter,
        Skyward::ORM::Connection::Pool.new(1, -> { recording.new(connection:, sent:) }),
        Skyward::ORM::Tables::ColumnTypes.new(reader),
        empty.adapter.tables(connection),
        check:
      )
    )
  end

  def insertion(table, returned_row = nil, conflict = nil)
    Skyward::ORM::Insertion.new(table, session:, returned_row:, conflict:)
  end

  def titles = rows(TablesFixtures::Todo).map { |row| [row.title, row.done] }

  def rows(table) = Skyward::ORM::Query.new(table, session).order(:id).to_a

  describe '#insert' do
    it 'refuses a row missing a required column before any SQL runs' do
      statements = traced do
        insertion(todo).insert(list_id: 1)
      rescue ArgumentError
        nil
      end

      assert_empty statements
    end

    it "refuses an Array, which isn't one value, before any SQL runs" do
      statements = traced do
        insertion(todo).insert(list_id: 1, title: ['c'])
      rescue ArgumentError
        nil
      end

      assert_empty statements
    end

    it 'refuses a value for a column the database generates before any SQL runs' do
      statements = traced do
        insertion(TablesFixtures::Searched).insert(title: 'Milk', search: 'milk')
      rescue ArgumentError
        nil
      end

      assert_empty statements
    end

    it "inserts a row with the database's defaults, and returns how many rows it inserted" do
      inserted = insertion(todo).insert(list_id: 1, title: 'Buy milk')

      assert_equal [1, [milk]], [inserted, rows(todo)]
    end

    it 'runs one INSERT, returning nothing' do
      assert_equal(
        [empty.shown(%(INSERT INTO "todos" ("list_id", "title") VALUES (?, ?)), [1, 'Buy milk'])],
        traced { insertion(todo).insert(list_id: 1, title: 'Buy milk') }
      )
    end

    it 'inserts the defaults given no values' do
      counter = Class.new(Skyward::ORM::Record) do
        table :counters
        attr_reader :id
      end
      connection.execute("CREATE TABLE counters (id #{empty.primary_key})")

      assert_equal [1, 1], [insertion(counter).insert, rows(counter).size]
    end

    describe 'into a bytes column' do
      upload = TablesFixtures::Upload
      every_byte = Array.new(256, &:itself).pack('C*')

      before do
        bytes = empty.adapter.sql_type(TestDatabase.column(:bytes))
        connection.execute(
          "CREATE TABLE uploads (id #{empty.primary_key}, content #{bytes} NOT NULL, thumbnail #{bytes})"
        )
      end

      it 'keeps every byte, and reads them back ==' do
        assert_equal [1, upload.new(id: 1, content: every_byte, thumbnail: nil)],
                     [insertion(upload).insert(content: every_byte), rows(upload).first]
      end
    end

    describe 'into a JSON column' do
      webhook = TablesFixtures::Webhook

      before do
        json = empty.adapter.sql_type(TestDatabase.column(:json))
        connection.execute(
          "CREATE TABLE webhooks (id #{empty.primary_key}, settings #{json} NOT NULL, payload #{json})"
        )
      end

      it "refuses a value JSON doesn't hold before any SQL runs" do
        statements = traced do
          insertion(webhook).insert(settings: { 'status' => :pending })
        rescue ArgumentError
          nil
        end

        assert_empty statements
      end

      it 'binds a Hash as one value, and reads it back ==' do
        settings = { 'retries' => 3, 'hooks' => [{ 'url' => 'ü', 'at' => 1.5 }, nil, false], 'big' => 2**70,
                     '{}' => {} }

        assert_equal [1, webhook.new(id: 1, settings:, payload: nil)],
                     [insertion(webhook).insert(settings:), rows(webhook).first]
      end
    end

    describe 'into an Array column' do
      arrayed = TablesFixtures::Arrayed
      elements = %i[integer float decimal string bool date time]
      values = {
        integers: [1, -2**62],
        floats: [1.5, 2],
        decimals: [BigDecimal('12345678901234567890.123456789'), 2],
        strings: ['a,b', 'say "hi"', '{x}', 'back\\slash', 'NULL', '', 'ü'],
        bools: [true, false],
        dates: [Date.new(2028, 2, 29)],
        times: [Time.new(2026, 11, 9, 21, 45, Rational('7.123456'), '+10:30')],
        weekdays: []
      }

      before do
        adapter = empty.adapter
        columns = elements.map { |element| "#{element}s #{adapter.sql_type(TestDatabase.column(:array, element:))}" }
        strings = adapter.sql_type(TestDatabase.column(:array, element: :string))
        required = columns.map { |column| "#{column} NOT NULL" }.join(', ')
        connection.execute(
          "CREATE TABLE arrays (id #{empty.primary_key}, #{required}, weekdays #{strings} NOT NULL, tags #{strings})"
        )
      end

      it "refuses an item that doesn't fit before any SQL runs" do
        statements = traced do
          insertion(arrayed).insert(**values, tags: ['a', nil])
        rescue ArgumentError
          nil
        end

        assert_empty statements
      end

      it "binds each Array as one value, and reads back frozen Arrays of each element's type" do
        inserted = insertion(arrayed).insert(**values, tags: nil)
        row = rows(arrayed).first
        read = arrayed.members.drop(1).filter_map { |name| row.public_send(name) }

        assert_equal [1, arrayed.new(id: 1, **values, tags: nil), [true], [true]],
                     [inserted, row, read.map(&:frozen?).uniq, read.flatten.map(&:frozen?).uniq]
      end

      it 'reads an Integer written to an Array of Float or of BigDecimal back as one' do
        insertion(arrayed).insert(**values)
        row = rows(arrayed).first

        assert_equal [[Float, Float], [BigDecimal, BigDecimal]], [row.floats.map(&:class), row.decimals.map(&:class)]
      end
    end

    describe 'into a BigDecimal column' do
      product = TablesFixtures::Product

      before do
        decimal = empty.adapter.sql_type(TestDatabase.column(:decimal))
        connection.execute(
          "CREATE TABLE products (id #{empty.primary_key}, price #{decimal} NOT NULL, discount #{decimal})"
        )
      end

      it "refuses a value a BigDecimal column doesn't hold before any SQL runs" do
        statements = traced do
          insertion(product).insert(price: 0.1)
        rescue ArgumentError
          nil
        end

        assert_empty statements
      end

      it 'reads a BigDecimal back with every digit, more than a Float holds' do
        price = BigDecimal('12345678901234567890.123456789')
        discount = BigDecimal('-0.000000000000000001')
        insertion(product).insert(price:, discount:)

        assert_equal(
          [[product.new(id: 1, price:, discount:), BigDecimal]],
          rows(product).map { |row| [row, row.price.class] }
        )
      end

      it 'takes an Integer, reading it back as a BigDecimal' do
        insertion(product).insert(price: 2)

        assert_equal([[BigDecimal(2), BigDecimal]], rows(product).map { |row| [row.price, row.price.class] })
      end
    end

    violations.each do |kind, (violation, sql, written)|
      it "returns a #{kind} violation, with the database's message" do
        insertion(todo).insert(list_id: 1, title: 'Buy milk')
        table, values = breaking.fetch(kind)

        assert_equal empty.violated(violation, sql, written), insertion(table).insert(**values)
      end
    end

    describe 'returning a row class' do
      it 'returns the row it inserted, returning only its members' do
        inserted = nil
        statements = traced { inserted = insertion(todo, title).insert(list_id: 1, title: 'Buy milk') }

        assert_equal [title.new(id: 1, title: 'Buy milk'), 'RETURNING "id", "title"'],
                     [inserted, statements.dig(0, 0)[/RETURNING.*/]]
      end

      it 'returns every column as the table class' do
        inserted = nil
        statements = traced { inserted = insertion(todo, todo).insert(list_id: 1, title: 'Buy milk') }
        returning = 'RETURNING "id", "list_id", "title", "priority", "due_on", "done", "created_at"'

        assert_equal [milk, returning], [inserted, statements.dig(0, 0)[/RETURNING.*/]]
      end

      it "returns a violation, with the database's message" do
        violation, sql, written = violations.fetch(:foreign_key)

        assert_equal empty.violated(violation, sql, written),
                     insertion(todo, title).insert(list_id: 9, title: 'Buy eggs')
      end
    end

    describe 'doing nothing on a conflict' do
      it 'inserts a row that conflicts with none, returning 1' do
        assert_equal [1, [['Buy milk', false]]],
                     [insertion(todo, nil, do_nothing).insert(list_id: 1, title: 'Buy milk'), titles]
      end

      it 'leaves the row it conflicts with as it was, returning 0' do
        insertion(todo).insert(list_id: 1, title: 'Buy milk')

        assert_equal [0, [['Buy milk', false]]],
                     [insertion(todo, nil, do_nothing).insert(list_id: 1, title: 'Buy milk', done: true), titles]
      end

      it 'returns the row it inserted as the row class' do
        assert_equal title.new(id: 1, title: 'Buy milk'),
                     insertion(todo, title, do_nothing).insert(list_id: 1, title: 'Buy milk')
      end

      it 'returns nil as the row class when it inserted none' do
        insertion(todo).insert(list_id: 1, title: 'Buy milk')

        assert_nil insertion(todo, title, do_nothing).insert(list_id: 1, title: 'Buy milk')
      end

      it 'returns a violation of another constraint' do
        violation, sql, written = violations.fetch(:foreign_key)

        assert_equal empty.violated(violation, sql, written),
                     insertion(todo, nil, do_nothing).insert(list_id: 9, title: 'Buy eggs')
      end
    end

    describe 'updating on a conflict' do
      it 'inserts a row that conflicts with none, returning 1' do
        assert_equal [1, [['Buy milk', true]]],
                     [insertion(todo, nil, do_update).insert(list_id: 1, title: 'Buy milk', done: true), titles]
      end

      it 'sets the columns of the row it conflicts with, returning 1' do
        insertion(todo).insert(list_id: 1, title: 'Buy milk')

        assert_equal [1, [milk.with(done: true)]],
                     [
                       insertion(todo, nil, do_update)
                         .insert(list_id: 1, title: 'Buy milk', priority: :high, done: true),
                       rows(todo)
                     ]
      end

      it 'returns the row it updated as the row class' do
        insertion(todo).insert(list_id: 1, title: 'Buy milk')

        assert_equal milk.with(done: true),
                     insertion(todo, todo, do_update).insert(list_id: 1, title: 'Buy milk', done: true)
      end

      describe 'when the database returns no row' do
        let(:recording) do
          Class.new(TestDatabase::Recording) do
            def execute(...)
              super
              []
            end
          end
        end

        it 'raises, since an update never skips the row' do
          assert_raises(IndexError) do
            insertion(todo, todo, do_update).insert(list_id: 1, title: 'Buy milk', done: true)
          end
        end
      end
    end

    describe 'with the check on' do
      let(:check) { true }

      it 'checks its table class before inserting' do
        assert_raises(Skyward::ORM::SchemaMismatch) { insertion(notes).insert }
      end

      it "checks and inserts a table class with a column the database generates, which it doesn't require" do
        searched = TablesFixtures::Searched

        assert_equal [1, [searched.new(id: 1, title: 'Buy Milk', search: 'buy milk')]],
                     [insertion(searched).insert(title: 'Buy Milk'), rows(searched)]
      end
    end
  end

  describe '#insert!' do
    it 'returns how many rows it inserted' do
      assert_equal 1, insertion(todo).insert!(list_id: 1, title: 'Buy milk')
    end

    violations.each do |kind, (violation, sql, written)|
      it "raises a #{kind} violation" do
        insertion(todo).insert(list_id: 1, title: 'Buy milk')
        table, values = breaking.fetch(kind)

        assert_raises_with_violation(empty.violated(violation, sql, written)) { insertion(table).insert!(**values) }
      end
    end
  end

  describe '#insert_all' do
    both = [{ list_id: 1, title: 'Buy milk' }, { list_id: 1, title: 'Buy eggs' }]

    it 'returns 0 for no rows, without touching the database' do
      inserted = nil
      statements = traced { inserted = insertion(todo).insert_all([]) }

      assert_equal [0, []], [inserted, statements]
    end

    it 'refuses a row its insert would refuse before any SQL runs' do
      statements = traced do
        insertion(todo).insert_all([*both, { list_id: 1 }])
      rescue ArgumentError
        nil
      end

      assert_empty statements
    end

    it 'refuses a value for a column the database generates before any SQL runs' do
      statements = traced do
        insertion(TablesFixtures::Searched).insert_all([{ title: 'Milk', search: 'milk' }])
      rescue ArgumentError
        nil
      end

      assert_empty statements
    end

    it "inserts each row with the database's defaults, and returns how many rows it inserted" do
      inserted = insertion(todo).insert_all(both)

      assert_equal [2, [milk, milk.with(id: 2, title: 'Buy eggs')]], [inserted, rows(todo)]
    end

    it 'runs one INSERT, returning nothing' do
      assert_equal(
        [empty.shown(
          %(INSERT INTO "todos" ("list_id", "title") VALUES (?, ?), (?, ?)),
          [1, 'Buy milk', 1, 'Buy eggs']
        )],
        traced { insertion(todo).insert_all(both) }
      )
    end

    violations.each do |kind, (violation, sql, written)|
      it "returns a #{kind} violation, with the database's message" do
        insertion(todo).insert(list_id: 1, title: 'Buy milk')
        table, values = breaking.fetch(kind)

        assert_equal empty.violated(violation, sql, written), insertion(table).insert_all([values])
      end
    end

    it 'inserts no row when any row breaks a constraint' do
      insertion(todo).insert_all([{ list_id: 1, title: 'Buy eggs' }, { list_id: 9, title: 'Buy rice' }])

      assert_equal 0, rows(todo).size
    end

    describe 'returning a row class' do
      it 'returns no rows for no rows, without touching the database' do
        inserted = nil
        statements = traced { inserted = insertion(todo, title).insert_all([]) }

        assert_equal [[], []], [inserted, statements]
      end

      it 'returns the rows it inserted, returning only their members' do
        inserted = nil
        statements = traced { inserted = insertion(todo, title).insert_all(both) }

        assert_equal [[title.new(id: 1, title: 'Buy milk'), title.new(id: 2, title: 'Buy eggs')],
                      'RETURNING "id", "title"'],
                     [inserted.sort_by(&:id), statements.dig(0, 0)[/RETURNING.*/]]
      end

      it "returns a violation, with the database's message" do
        violation, sql, written = violations.fetch(:foreign_key)

        assert_equal empty.violated(violation, sql, written),
                     insertion(todo, title).insert_all([{ list_id: 9, title: 'Buy eggs' }])
      end
    end

    describe 'with a conflict' do
      let(:done) { both.map { |row| { **row, done: true } } }

      before { insertion(todo).insert(list_id: 1, title: 'Buy milk') }

      it 'inserts only the rows that conflict with none, returning how many' do
        assert_equal [1, [['Buy milk', false], ['Buy eggs', false]]],
                     [insertion(todo, nil, do_nothing).insert_all(both), titles]
      end

      it 'returns only the rows it inserted as the row class' do
        assert_equal ['Buy eggs'], insertion(todo, title, do_nothing).insert_all(both).map(&:title)
      end

      it 'updates the rows that conflict and inserts the rest, returning how many it did either to' do
        assert_equal [2, [['Buy milk', true], ['Buy eggs', true]]],
                     [insertion(todo, nil, do_update).insert_all(done), titles]
      end

      it 'returns the rows it updated and inserted as the row class' do
        assert_equal ['Buy eggs', 'Buy milk'], insertion(todo, title, do_update).insert_all(done).map(&:title).sort
      end
    end

    describe 'with the check on' do
      let(:check) { true }

      it 'checks its table class before inserting' do
        assert_raises(Skyward::ORM::SchemaMismatch) { insertion(notes).insert_all([{ id: 1 }]) }
      end

      it "checks and inserts a table class with a column the database generates, which it doesn't require" do
        searched = TablesFixtures::Searched

        assert_equal [2, ['buy milk', 'buy eggs']],
                     [insertion(searched).insert_all([{ title: 'Buy Milk' }, { title: 'Buy Eggs' }]),
                      rows(searched).map(&:search)]
      end
    end
  end

  describe '#insert_all!' do
    it 'returns how many rows it inserted' do
      assert_equal 2,
                   insertion(todo).insert_all!([{ list_id: 1, title: 'Buy milk' }, { list_id: 1, title: 'Buy eggs' }])
    end

    violations.each do |kind, (violation, sql, written)|
      it "raises a #{kind} violation" do
        insertion(todo).insert(list_id: 1, title: 'Buy milk')
        table, values = breaking.fetch(kind)

        assert_raises_with_violation(empty.violated(violation, sql, written)) { insertion(table).insert_all!([values]) }
      end
    end
  end
end
