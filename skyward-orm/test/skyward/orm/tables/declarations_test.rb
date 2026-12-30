# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Tables::Declarations do
  tables = Skyward::ORM::Tables
  fixtures = File.expand_path('../../../fixtures/tables/tables_fixtures.rb', __dir__)
  source = File.readlines(fixtures, chomp: true)
  line_of = ->(snippet) { source.index { |text| text.include?(snippet) }.to_i + 1 }

  let(:table) { Class.new { extend Skyward::ORM::Tables::Declarations } }

  it "builds the README's Todo schema" do
    expected = tables::Schema.new(
      table: :todos,
      primary_key: :id,
      columns: TablesFixtures::Todo.fields.to_h { |field| [field.name, tables::Columns.read(field)] },
      references: [tables::Reference.new(column: :list_id, table: TablesFixtures::List, on_delete: :cascade)],
      defaults: { priority: :normal, done: false, created_at: Skyward.sql('now()') },
      checks: [tables::Check.new(column: :title, rule: Skyward.sql('length("title") BETWEEN 1 AND 200'))],
      uniques: [],
      indexes: [%i[list_id done]]
    )

    assert_equal expected, TablesFixtures::Todo.schema
  end

  describe '#schema' do
    it 'is empty, with the primary key id, until something is declared' do
      assert_same tables::Declarations::EMPTY, table.schema
    end
  end

  describe '#declared_at' do
    it 'is the file and line of each name a declaration names' do
      fixture = TablesFixtures::Misspelt
      declared = [
        TablesFixtures::Todo.declared_at(:table, :todos),
        fixture.declared_at(:primary_key, :cdoe),
        fixture.declared_at(:unique, :emial),
        fixture.declared_at(:check, :titel),
        fixture.declared_at(:index, :due_on),
        fixture.declared_at(:field, :email)
      ]
      snippets = ['table :todos', 'primary_key :cdoe', 'unique :emial', 'check :titel', 'index :lsit_id',
                  'field :email']

      assert_equal snippets.map { |snippet| [fixtures, line_of.call(snippet)] }, declared
    end

    it 'is nil for a name no declaration names' do
      assert_nil TablesFixtures::Keyless.declared_at(:primary_key, :id)
    end

    it 'keeps none for an anonymous class' do
      table.index :done

      assert_nil table.declared_at(:index, :done)
    end

    it "keeps none for eval'd code, whose lines have no absolute path" do
      table.define_singleton_method(:name) { 'Named' }
      table.instance_eval('index :done', __FILE__, __LINE__)

      assert_nil table.declared_at(:index, :done)
    end
  end

  describe '#table_name' do
    it 'is the declared table' do
      table.table :todos

      assert_equal :todos, table.table_name
    end

    it "says to declare a table when there isn't one" do
      assert_raises_with_message(Skyward::Core::BootError, "#{table} has no table. Add `table :name` to its body.") do
        table.table_name
      end
    end

    it "points at the class's name" do
      expected = <<~MESSAGE.chomp
        TablesFixtures::Typed has no table. Add `table :name` to its body.

            #{fixtures.delete_prefix("#{Dir.pwd}/")}:#{line_of.call('class Typed <')}
            class Typed < Skyward::ORM::Record
                  ^^^^^
      MESSAGE

      assert_raises_with_message(Skyward::Core::BootError, expected) { TablesFixtures::Typed.table_name }
    end
  end

  describe '#table' do
    it 'names the table' do
      table.table :todos

      assert_equal :todos, table.schema.table
    end

    it "refuses a name that isn't a Symbol" do
      assert_raises_with_message(
        ArgumentError,
        "#{table} table \"todos\": the table's name must be a Symbol, such as :todos"
      ) { table.table 'todos' }
    end
  end

  describe '#field' do
    def field(...)
      table.field(...)
      table.schema
    end

    def refused(&) = assert_raises(ArgumentError, &)

    it 'refuses on_delete: without references:' do
      assert_raises_with_message(
        ArgumentError,
        "#{table} field :list_id: on_delete: needs references:"
      ) { table.field :list_id, :integer, description: 'Its list.', on_delete: :cascade }
    end

    it 'refuses references: to something that is not a class' do
      assert_raises_with_message(
        ArgumentError,
        "#{table} field :list_id: it references :lists, which isn't a table class"
      ) { table.field :list_id, :integer, description: 'Its list.', references: :lists }
    end

    it 'refuses references: to a class that is not a table class' do
      assert_raises_with_message(
        ArgumentError,
        "#{table} field :list_id: it references String, which isn't a table class"
      ) { table.field :list_id, :integer, description: 'Its list.', references: String }
    end

    it "refuses an on_delete: SQL doesn't have" do
      assert_raises_with_message(
        ArgumentError,
        "#{table} field :list_id: on_delete: is :destroy, but it can only be " \
        ':cascade, :restrict, :set_null, :set_default, :no_action or nil'
      ) do
        table.field(
          :list_id,
          :integer,
          description: 'Its list.',
          references: TablesFixtures::List,
          on_delete: :destroy
        )
      end
    end

    it "refuses what the field's type and options can't be" do
      assert_raises_with_message(
        ArgumentError,
        "#{table} field :title: length: must be a Range of Integers, such as 1..200, not 200"
      ) { table.field :title, :string, description: 'The title.', length: 200 }
    end

    it 'refuses a type no column has' do
      assert_raises_with_message(
        ArgumentError,
        "#{table} field :list: list is TablesFixtures::List, which isn't a column type. " \
        "#{tables::Columns::COLUMN_TYPES}"
      ) { table.field :list, TablesFixtures::List, description: 'Its list.' }
    end

    it 'refuses a length for a list' do
      assert_raises_with_message(
        ArgumentError,
        "#{table} field :tags: length: can't limit a list in a table"
      ) { table.field :tags, [:string], description: 'Its tags.', length: 1..3 }
    end

    it 'refuses a column it already has' do
      table.field :id, :integer, description: 'The id.'

      assert_raises_with_message(
        ArgumentError,
        "#{table} field :id: it already has a field id. Define each field once"
      ) { table.field :id, :string, description: 'The id.', default: '' }
    end

    it 'leaves its schema as it was when it refuses' do
      table.field :id, :integer, description: 'The id.'
      schema = table.schema
      refused { table.field :id, :string, description: 'The id.', default: '' }

      assert_equal schema, table.schema
    end

    it 'adds each field as a column, in order' do
      field(:id, :integer, description: 'The id.')

      assert_equal(
        {
          id: tables::Column.new(name: :id, type: :integer, nullable: false, union: [], element: nil),
          title: tables::Column.new(name: :title, type: :string, nullable: true, union: [], element: nil)
        },
        field(:title, table.nullable(:string), description: 'The title.').columns
      )
    end

    it "adds a column that isn't given a description" do
      field(:id, :integer)

      assert_equal [nil], table.fields.map(&:description)
    end

    it 'adds a foreign key, with no on_delete: unless one is given' do
      field(:list_id, :integer, description: 'Its list.', references: TablesFixtures::List)
      schema = field(
        :owner_id,
        :integer,
        description: 'Its owner.',
        references: TablesFixtures::List,
        on_delete: :set_null
      )

      assert_equal(
        [
          tables::Reference.new(column: :list_id, table: TablesFixtures::List, on_delete: nil),
          tables::Reference.new(column: :owner_id, table: TablesFixtures::List, on_delete: :set_null)
        ],
        schema.references
      )
    end

    it 'keeps each default, a value or SQL' do
      field(:done, :boolean, description: "Whether it's done.", default: false)
      schema = field(:created_at, :time, description: 'When.', default: Skyward.sql('now()'))

      assert_equal({ done: false, created_at: Skyward.sql('now()') }, schema.defaults)
    end

    it 'checks each limit' do
      field(:title, :string, description: 'The title.', length: 1..200)

      assert_equal(
        [
          tables::Check.new(column: :title, rule: Skyward.sql('length("title") BETWEEN 1 AND 200')),
          tables::Check.new(column: :rank, rule: Skyward.sql('"rank" >= 0'))
        ],
        field(:rank, :integer, description: 'The rank.', range: (0..)).checks
      )
    end

    it 'builds rows of the fields so far' do
      field(:id, :integer, description: 'The id.')
      field(:title, :string, description: 'The title.')
      row = table.allocate
      row.send(:initialize_columns, { id: 1, title: 'Buy milk' })

      assert_equal({ id: 1, title: 'Buy milk' }, row.to_h)
    end

    it "redefines the rows' methods without a warning" do
      field(:id, :integer, description: 'The id.')
      verbose = $VERBOSE
      $VERBOSE = true

      assert_silent { table.field :title, :string, description: 'The title.' }
    ensure
      $VERBOSE = verbose
    end
  end

  describe '#primary_key' do
    it 'names the primary key' do
      table.primary_key :uuid

      assert_equal :uuid, table.schema.primary_key
    end

    it "refuses a column that isn't a Symbol" do
      assert_raises_with_message(
        ArgumentError,
        "#{table} primary_key \"uuid\": a column's name must be a Symbol, such as :title"
      ) { table.primary_key 'uuid' }
    end
  end

  describe '#unique' do
    it 'adds a unique constraint on its columns' do
      table.unique :email
      table.unique :list_id, :title

      assert_equal [[:email], %i[list_id title]], table.schema.uniques
    end

    it 'refuses no columns' do
      assert_raises_with_message(ArgumentError, "#{table} unique: it needs at least one column") { table.unique }
    end

    it "refuses a column that isn't a Symbol" do
      assert_raises_with_message(
        ArgumentError,
        "#{table} unique :list_id, \"title\": a column's name must be a Symbol, such as :title"
      ) { table.unique :list_id, 'title' }
    end
  end

  describe '#check' do
    it 'adds each check, for its column' do
      table.check :title, Skyward.sql('length(title) > 0')
      table.check :body, Skyward.sql("body <> ''")

      assert_equal(
        [
          tables::Check.new(column: :title, rule: Skyward.sql('length(title) > 0')),
          tables::Check.new(column: :body, rule: Skyward.sql("body <> ''"))
        ],
        table.schema.checks
      )
    end

    it "refuses a column that isn't a Symbol" do
      assert_raises_with_message(
        ArgumentError,
        "#{table} check \"title\": a column's name must be a Symbol, such as :title"
      ) { table.check 'title', Skyward.sql('length(title) > 0') }
    end

    it 'refuses a plain String' do
      assert_raises_with_message(
        ArgumentError,
        "#{table} check :title: write the SQL as Skyward.sql(\"length(title) > 0\"), not a plain String"
      ) { table.check :title, 'length(title) > 0' }
    end

    it 'refuses anything else in place of SQL' do
      assert_raises_with_message(
        ArgumentError,
        "#{table} check :title: it takes Skyward.sql(\"...\"), not 200"
      ) { table.check :title, 200 }
    end
  end

  describe '#index' do
    it 'adds an index on its columns' do
      table.index :list_id, :done

      assert_equal [%i[list_id done]], table.schema.indexes
    end

    it 'refuses no columns' do
      assert_raises_with_message(ArgumentError, "#{table} index: it needs at least one column") { table.index }
    end
  end
end
