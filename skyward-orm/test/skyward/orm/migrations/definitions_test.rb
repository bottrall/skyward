# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/migrations/migrations_fixtures'

describe Skyward::ORM::Migrations::Definitions do
  fixtures = MigrationsFixtures
  definitions = Skyward::ORM::Migrations::Definitions

  def column(klass, name) = klass.schema.columns.fetch(name)

  def constraint(name, kind, columns, definition, references = nil)
    Skyward::ORM::Catalog::Constraint.new(name:, kind:, columns:, references:, definition:)
  end

  describe '.constraints' do
    it 'names each constraint as PostgreSQL names an unnamed one, column by column as each lists them, then the ' \
       'uniques on more than one column' do
      expected = [
        constraint('members_pkey', :primary_key, [:email], 'PRIMARY KEY ("email")'),
        constraint(
          'members_list_id_fkey',
          :foreign_key,
          [:list_id],
          'FOREIGN KEY ("list_id") REFERENCES "lists" ON DELETE SET NULL',
          :lists
        ),
        constraint(
          'members_mentor_email_fkey',
          :foreign_key,
          [:mentor_email],
          'FOREIGN KEY ("mentor_email") REFERENCES "members"',
          :members
        ),
        constraint('members_handle_key', :unique, [:handle], 'UNIQUE ("handle")'),
        constraint('members_handle_check', :check, [:handle], 'CHECK (length("handle") >= 3)'),
        constraint('members_handle_check1', :check, [:handle], 'CHECK (handle = lower(handle))'),
        constraint('members_nickname_check', :check, [:nickname], 'CHECK (length("nickname") <= 20)'),
        constraint('members_role_check', :check, [:role], %(CHECK ("role" IN ('admin', 'member')))),
        constraint('members_list_id_handle_key', :unique, %i[list_id handle], 'UNIQUE ("list_id", "handle")')
      ]

      assert_equal expected, definitions.constraints(fixtures::Member, fixtures::Member.schema.columns.values)
    end

    it "checks a string union's column holds one of its strings, quoted" do
      sized = Class.new(Skyward::ORM::Record) do
        table :shirts
        field :size, :untyped, description: 'The size.'
      end
      size = Skyward::ORM::Tables::Column.new(
        name: :size, type: :string_enum, nullable: false, union: ['small', "men's"], element: nil
      )

      assert_equal [constraint('shirts_size_check', :check, [:size], %(CHECK ("size" IN ('small', 'men''s'))))],
                   definitions.constraints(sized, [size])
    end

    it "checks an integer union's column holds one of its Integers, unquoted" do
      termed = Class.new(Skyward::ORM::Record) do
        table :terms
        field :payments, enum(12, 24), description: 'The payments a year.'
      end

      assert_equal [constraint('terms_payments_check', :check, [:payments], 'CHECK ("payments" IN (12, 24))')],
                   definitions.constraints(termed, termed.schema.columns.values)
    end

    it 'writes a length with both bounds as BETWEEN' do
      found = definitions.constraints(fixtures::Todo, fixtures::Todo.schema.columns.values).find do |had|
        had.kind == :check
      end

      assert_equal 'CHECK (length("title") BETWEEN 1 AND 200)', found&.definition
    end
  end

  describe '.indexes' do
    it 'names each index after its table and columns' do
      expected = Skyward::ORM::Catalog::Index.new(
        name: 'todos_list_id_done_index',
        columns: %i[list_id done],
        unique: false,
        definition: 'CREATE INDEX "todos_list_id_done_index" ON "todos" ("list_id", "done")'
      )

      assert_equal [expected], definitions.indexes(fixtures::Todo)
    end
  end

  describe '.default' do
    it 'writes a value as its adapter stores it, an expression as its adapter writes one, and nil for none' do
      found = [
        definitions.default(fixtures::Todo, column(fixtures::Todo, :done), Skyward::ORM::Adapters::SQLite),
        definitions.default(fixtures::Todo, column(fixtures::Todo, :created_at), Skyward::ORM::Adapters::SQLite),
        definitions.default(fixtures::Todo, column(fixtures::Todo, :created_at), Skyward::ORM::Adapters::PostgreSQL),
        definitions.default(fixtures::Todo, column(fixtures::Todo, :title), Skyward::ORM::Adapters::SQLite)
      ]

      assert_equal ['0', '(CURRENT_TIMESTAMP)', 'CURRENT_TIMESTAMP', nil], found
    end

    it "writes a JSON column's default as JSON" do
      settings = column(fixtures::Webhook, :settings)

      assert_equal %('{"retries":3,"it''s":[1.5,null,{"on":true}],"ü":""}'),
                   definitions.default(fixtures::Webhook, settings, Skyward::ORM::Adapters::PostgreSQL)
    end

    it "writes an Array column's default quoted, as each adapter stores an array, an empty one as {} and []" do
      columns = [column(fixtures::Shelf, :integers), column(fixtures::Shelf, :strings)]
      written = [Skyward::ORM::Adapters::PostgreSQL, Skyward::ORM::Adapters::SQLite].map do |adapter|
        columns.map { |column| definitions.default(fixtures::Shelf, column, adapter) }
      end

      assert_equal [["'{}'", %('{it''s,"a,b","say \\"hi\\"","NULL",""}')],
                    ["'[]'", %('["it''s","a,b","say \\"hi\\"","NULL",""]')]],
                   written
    end

    it "writes a BigDecimal column's default as each adapter does, an Integer as a decimal" do
      columns = [column(fixtures::Product, :price), column(fixtures::Product, :fee)]
      written = [Skyward::ORM::Adapters::PostgreSQL, Skyward::ORM::Adapters::SQLite].map do |adapter|
        columns.map { |column| definitions.default(fixtures::Product, column, adapter) }
      end

      assert_equal [%w[1.5 -2.0], ["'1.5'", "'-2.0'"]], written
    end
  end

  describe '.value_default' do
    postgresql = Skyward::ORM::Adapters::PostgreSQL
    sqlite = Skyward::ORM::Adapters::SQLite

    it "writes bytes as each adapter's bytes literal" do
      assert_equal(
        ["'\\xff00'", "x'ff00'"],
        [postgresql, sqlite].map do |adapter|
          definitions.value_default(adapter, :bytes, "\xFF\x00", "\xFF\x00")
        end
      )
    end

    it 'writes a finite decimal as each adapter does' do
      assert_equal(
        ['1.5', "'1.5'"],
        [postgresql, sqlite].map do |adapter|
          definitions.value_default(adapter, :decimal, BigDecimal('1.5'), '1.5')
        end
      )
    end

    it 'writes a value of any type but bytes or a decimal as its literal, and one of no type Skyward ORM reads' do
      assert_equal(
        ['1.5', '1.5', "'x'"],
        [[:float, 1.5], [nil, 1.5], [:string, 'x']].map do |type, value|
          definitions.value_default(sqlite, type, value, value)
        end
      )
    end

    it "quotes a decimal Infinity, which isn't a number SQL reads" do
      assert_equal "'Infinity'", definitions.value_default(postgresql, :decimal, BigDecimal('Infinity'), 'Infinity')
    end
  end

  describe '.inline' do
    it "writes a constraint as a column's own" do
      found = definitions.constraints(fixtures::Member, fixtures::Member.schema.columns.values).first(4)

      assert_equal(
        [
          'CONSTRAINT "members_pkey" PRIMARY KEY',
          'CONSTRAINT "members_list_id_fkey" REFERENCES "lists" ON DELETE SET NULL',
          'CONSTRAINT "members_mentor_email_fkey" REFERENCES "members"',
          'CONSTRAINT "members_handle_key" UNIQUE'
        ],
        found.map { |had| definitions.inline(had) }
      )
    end
  end

  describe '.literal' do
    it 'writes a quoted string, a number or boolean as it is, and anything else as its text' do
      assert_equal(
        ["'it''s'", '1.5', 'true', "'2026-10-18'"],
        ["it's", 1.5, true, Date.new(2026, 10, 18)].map { |value| definitions.literal(value) }
      )
    end
  end
end
