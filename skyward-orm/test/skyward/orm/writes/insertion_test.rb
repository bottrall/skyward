# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/insertions/insertions_fixtures'

describe Skyward::ORM::Writes::Insertion do
  todo = TablesFixtures::Todo
  title = TablesFixtures::TodoTitle
  include InsertionsFixtures

  def ignoring(**values) = insertion(TablesFixtures::Todo, **values).on_conflict_do_nothing(:title)

  def upserting(**values) = insertion(TablesFixtures::Todo, **values).on_conflict_do_update(:title, set: [:done])

  describe '#initialize' do
    it 'is frozen' do
      assert_predicate insertion(todo), :frozen?
    end
  end

  describe '#on_conflict_do_nothing' do
    it "refuses a column the table doesn't have" do
      assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo has no column titel. Did you mean title?') do
        insertion(todo).on_conflict_do_nothing(:titel)
      end
    end

    it 'returns a new insertion, leaving the one it started from as it was' do
      plain = insertion(todo, list_id: 1, title: 'Buy milk')
      plain.on_conflict_do_nothing.run

      assert_kind_of Skyward::ORM::Violation, plain.run
    end
  end

  describe '#on_conflict_do_update' do
    it 'refuses no columns to set' do
      assert_raises(ArgumentError) { insertion(todo).on_conflict_do_update(:title, set: []) }
    end
  end

  describe '#returning' do
    it "refuses a row class with a field the table doesn't have" do
      assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo has no column open.') do
        insertion(todo).returning(TablesFixtures::OpenCount)
      end
    end

    it 'runs nothing until run' do
      assert_empty(traced { insertion(todo, list_id: 1, title: 'Buy milk').returning(todo) })
    end
  end

  describe '#run' do
    it 'refuses a row missing a required column before any SQL runs' do
      statements = traced do
        insertion(todo, list_id: 1).run
      rescue ArgumentError
        nil
      end

      assert_empty statements
    end

    it "refuses an Array, which isn't one value, before any SQL runs" do
      statements = traced do
        insertion(todo, list_id: 1, title: ['c']).run
      rescue ArgumentError
        nil
      end

      assert_empty statements
    end

    it 'refuses a value for a column the database generates before any SQL runs' do
      statements = traced do
        insertion(TablesFixtures::Searched, title: 'Milk', search: 'milk').run
      rescue ArgumentError
        nil
      end

      assert_empty statements
    end

    it "inserts a row with the database's defaults, and returns how many rows it inserted" do
      inserted = insertion(todo, list_id: 1, title: 'Buy milk').run

      assert_equal [1, [milk]], [inserted, rows(todo)]
    end

    it 'runs one INSERT, returning nothing' do
      assert_equal(
        [empty.shown(%(INSERT INTO "todos" ("list_id", "title") VALUES (?, ?)), [1, 'Buy milk'])],
        traced { insertion(todo, list_id: 1, title: 'Buy milk').run }
      )
    end

    it 'inserts the defaults given no values' do
      counter = Class.new(Skyward::ORM::Record) do
        table :counters
        field :id, :untyped, description: 'The id.'
      end
      connection.execute("CREATE TABLE counters (id #{empty.primary_key})")

      assert_equal [1, 1], [insertion(counter).run, rows(counter).size]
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
                     [insertion(upload, content: every_byte).run, rows(upload).first]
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
          insertion(webhook, settings: { 'status' => :pending }).run
        rescue ArgumentError
          nil
        end

        assert_empty statements
      end

      it 'binds a Hash as one value, and reads it back ==' do
        settings = { 'retries' => 3, 'hooks' => [{ 'url' => 'ü', 'at' => 1.5 }, nil, false], 'big' => 2**70,
                     '{}' => {} }

        assert_equal [1, webhook.new(id: 1, settings:, payload: nil)],
                     [insertion(webhook, settings:).run, rows(webhook).first]
      end
    end

    describe 'into an Array column' do
      arrayed = TablesFixtures::Arrayed
      elements = %i[integer float decimal string boolean date time]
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
        columns = elements.map do |element|
          "#{element.to_s.sub('boolean', 'bool')}s #{adapter.sql_type(TestDatabase.column(:array, element:))}"
        end
        strings = adapter.sql_type(TestDatabase.column(:array, element: :string))
        required = columns.map { |column| "#{column} NOT NULL" }.join(', ')
        connection.execute(
          "CREATE TABLE arrays (id #{empty.primary_key}, #{required}, weekdays #{strings} NOT NULL, tags #{strings})"
        )
      end

      it "refuses an item that doesn't fit before any SQL runs" do
        statements = traced do
          insertion(arrayed, **values, tags: ['a', nil]).run
        rescue ArgumentError
          nil
        end

        assert_empty statements
      end

      it "binds each Array as one value, and reads back frozen Arrays of each element's type" do
        inserted = insertion(arrayed, **values, tags: nil).run
        row = rows(arrayed).first
        read = arrayed.fields.map(&:name).drop(1).filter_map { |name| row.public_send(name) }

        assert_equal [1, arrayed.new(id: 1, **values, tags: nil), [true], [true]],
                     [inserted, row, read.map(&:frozen?).uniq, read.flatten.map(&:frozen?).uniq]
      end

      it 'reads an Integer written to an Array of Float or of BigDecimal back as one' do
        insertion(arrayed, **values).run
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
          insertion(product, price: 0.1).run
        rescue ArgumentError
          nil
        end

        assert_empty statements
      end

      it 'reads a BigDecimal back with every digit, more than a Float holds' do
        price = BigDecimal('12345678901234567890.123456789')
        discount = BigDecimal('-0.000000000000000001')
        insertion(product, price:, discount:).run

        assert_equal(
          [[product.new(id: 1, price:, discount:), BigDecimal]],
          rows(product).map { |row| [row, row.price.class] }
        )
      end

      it 'takes an Integer, reading it back as a BigDecimal' do
        insertion(product, price: 2).run

        assert_equal([[BigDecimal(2), BigDecimal]], rows(product).map { |row| [row.price, row.price.class] })
      end
    end

    it "returns a violation, with the database's message" do
      assert_equal violation, insertion(todo, list_id: 9, title: 'Buy eggs').run
    end

    describe 'returning a row class' do
      it 'returns the row it inserted, returning only its members' do
        inserted = nil
        statements = traced { inserted = insertion(todo, list_id: 1, title: 'Buy milk').returning(title).run }

        assert_equal [title.new(id: 1, title: 'Buy milk'), 'RETURNING "id", "title"'],
                     [inserted, statements.dig(0, 0)[/RETURNING.*/]]
      end

      it 'returns every column as its table class when given no row class' do
        inserted = nil
        statements = traced { inserted = insertion(todo, list_id: 1, title: 'Buy milk').returning.run }
        returning = 'RETURNING "id", "list_id", "title", "priority", "due_on", "done", "created_at"'

        assert_equal [milk, returning], [inserted, statements.dig(0, 0)[/RETURNING.*/]]
      end

      it "returns a violation, with the database's message" do
        assert_equal violation, insertion(todo, list_id: 9, title: 'Buy eggs').returning(title).run
      end
    end

    describe 'doing nothing on a conflict' do
      it 'inserts a row that conflicts with none, returning 1' do
        assert_equal [1, [['Buy milk', false]]], [ignoring(list_id: 1, title: 'Buy milk').run, titles]
      end

      it 'leaves the row it conflicts with as it was, returning 0' do
        insertion(todo, list_id: 1, title: 'Buy milk').run

        assert_equal [0, [['Buy milk', false]]], [ignoring(list_id: 1, title: 'Buy milk', done: true).run, titles]
      end

      it 'returns the row it inserted as the row class' do
        assert_equal title.new(id: 1, title: 'Buy milk'), ignoring(list_id: 1, title: 'Buy milk').returning(title).run
      end

      it 'returns nil as the row class when it inserted none' do
        insertion(todo, list_id: 1, title: 'Buy milk').run

        assert_nil ignoring(list_id: 1, title: 'Buy milk').returning(title).run
      end

      it 'returns a violation of another constraint' do
        assert_equal violation, ignoring(list_id: 9, title: 'Buy eggs').run
      end
    end

    describe 'updating on a conflict' do
      it 'inserts a row that conflicts with none, returning 1' do
        assert_equal [1, [['Buy milk', true]]], [upserting(list_id: 1, title: 'Buy milk', done: true).run, titles]
      end

      it 'sets the columns of the row it conflicts with, returning 1' do
        insertion(todo, list_id: 1, title: 'Buy milk').run

        assert_equal [1, [milk.with(done: true)]],
                     [
                       upserting(list_id: 1, title: 'Buy milk', priority: :high, done: true).run,
                       rows(todo)
                     ]
      end

      it 'returns the row it updated as the row class' do
        insertion(todo, list_id: 1, title: 'Buy milk').run

        assert_equal milk.with(done: true), upserting(list_id: 1, title: 'Buy milk', done: true).returning(todo).run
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
            upserting(list_id: 1, title: 'Buy milk', done: true).returning(todo).run
          end
        end
      end
    end

    describe 'with the check on' do
      let(:check) { true }

      it 'checks its table class before inserting' do
        assert_raises(Skyward::ORM::SchemaMismatch) { insertion(notes).run }
      end

      it "checks and inserts a table class with a column the database generates, which it doesn't require" do
        searched = TablesFixtures::Searched

        assert_equal [1, [searched.new(id: 1, title: 'Buy Milk', search: 'buy milk')]],
                     [insertion(searched, title: 'Buy Milk').run, rows(searched)]
      end
    end
  end

  describe '#run!' do
    it 'raises the violation run returns' do
      assert_raises_with_violation(violation) { insertion(todo, list_id: 9, title: 'Buy eggs').run! }
    end

    it 'returns how many rows it inserted' do
      assert_equal 1, insertion(todo, list_id: 1, title: 'Buy milk').run!
    end
  end
end
