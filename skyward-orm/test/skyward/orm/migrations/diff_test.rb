# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/migrations/migrations_fixtures'
require_relative '../../../fixtures/changes/changes_fixtures'
require_relative '../../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Migrations::Diff do
  fixtures = MigrationsFixtures
  fixture = File.expand_path(
    '../../../fixtures/migrations/migrations_fixtures.rb',
    __dir__
  ).delete_prefix("#{Dir.pwd}/")
  todos_line = File.readlines(fixture).index { |text| text.include?('table :todos') }.to_i + 1
  changed = ChangesFixtures
  migrations = Skyward::ORM::Migrations
  catalog = Skyward::ORM::Catalog
  readers = %w[migrations changes tables].to_h do |name|
    builder = Skyward::Core::Signatures.load(File.expand_path("../../../fixtures/#{name}/sig", __dir__))
    [name, Skyward::Core::Types::Reader.new(builder, refinements: Skyward::ORM::Tables::ColumnTypes::REFINEMENTS)]
  end

  let(:column_types) { Skyward::ORM::Tables::ColumnTypes.new(readers.fetch('migrations')) }
  let(:changes_types) { Skyward::ORM::Tables::ColumnTypes.new(readers.fetch('changes')) }
  let(:asked) { [] }
  let(:yes) { [] }
  let(:title_check) { item_table.constraints.find { |constraint| constraint.name == 'items_title_check' } }

  def rename
    lambda do |table, from, to|
      asked.push([table, from, to])
      yes.include?([from, to])
    end
  end

  def changes(classes, tables = [], types: column_types)
    sqlite = Skyward::ORM::Adapters::SQLite
    database = TestDatabase.database(sqlite, types, tables) { sqlite.connect(':memory:') }
    Skyward::ORM::Migrations::Diff.changes(classes, database, rename)
  end

  def table(name, columns)
    Skyward::ORM::Catalog::Table.new(
      name:,
      columns: columns.map do |column|
        Skyward::ORM::Catalog::Column.new(name: column, type: 'TEXT', nullable: true, default: nil, generated: nil)
      end,
      indexes: [],
      constraints: []
    )
  end

  def items(&change)
    connection = Skyward::ORM::Adapters::SQLite.connect(':memory:')
    created = [ChangesFixtures::Owner, ChangesFixtures::Item].map do |klass|
      Skyward::ORM::Migrations::CreateTable.new(klass:, columns: changes_types.columns(klass))
    end
    sql = Skyward::ORM::Migrations::Script.write(created, Skyward::ORM::Adapters::SQLite)
    connection.execute_batch(sql.split("-- down\n").fetch(0))
    Skyward::ORM::Adapters::SQLite.tables(connection).map do |table|
      table.name == :items && change ? yield(table) : table
    end
  end

  def item_table = items.find { |table| table.name == :items }

  def edits(klass, tables = items)
    changes([ChangesFixtures::Owner, klass], tables, types: changes_types).flat_map(&:edits)
  end

  def column(klass, name) = changes_types.columns(klass).find { |column| column.name == name }

  def renamed_columns(table, renames)
    table.with(columns: table.columns.map { |column| column.with(name: renames.fetch(column.name, column.name)) })
  end

  def index(name, columns, definition, unique: false)
    Skyward::ORM::Catalog::Index.new(name:, columns:, unique:, definition:)
  end

  def constraint(name, kind, columns, definition, references = nil)
    Skyward::ORM::Catalog::Constraint.new(name:, kind:, columns:, references:, definition:)
  end

  def with_title_check(table, **change)
    table.with(
      constraints: table.constraints.map do |constraint|
        constraint.name == 'items_title_check' ? constraint.with(**change) : constraint
      end
    )
  end

  def items_with(indexes: [], constraints: [])
    items { |had| had.with(indexes: had.indexes + indexes, constraints: had.constraints + constraints) }
  end

  def made(kind, items_constraints, sql)
    database = TestDatabase.empty(kind)
    adapter = database.adapter
    connection = database.connect
    created = [ChangesFixtures::Owner, ChangesFixtures::Item].map do |klass|
      Skyward::ORM::Migrations::CreateTable.new(klass:, columns: changes_types.columns(klass))
    end
    up = Skyward::ORM::Migrations::Script.write(created, adapter).split("-- down\n").fetch(0)
    owners_keys_to_reference = "CREATE UNIQUE INDEX owners_id_name_index ON owners (id, name);\n" \
                               "CREATE UNIQUE INDEX owners_name_index ON owners (name);\n"
    connection.execute_batch(
      up.sub(/(CREATE TABLE items \(.*?)\n\);/m) do
        "#{owners_keys_to_reference}#{[Regexp.last_match(1), *items_constraints].join(",\n  ")}\n);"
      end
    )
    connection.execute_batch(sql)
    TestDatabase.database(adapter, changes_types) { connection }
  end

  describe '.changes' do
    it "checks each class's declarations name its columns" do
      broken = Class.new(Skyward::ORM::Record) do
        index :missing
        attr_reader :id
      end

      expected = "#{broken} has no column missing, which its index names. " \
                 'Add `attr_reader :missing`, or fix the name.'

      assert_raises_with_message(Skyward::Core::BootError, expected) { changes([broken]) }
    end

    it 'refuses classes that share a table' do
      expected = <<~MESSAGE.chomp
        MigrationsFixtures::NotedTodo and MigrationsFixtures::Todo each declare table :todos. Give each table one class.

            #{fixture}:#{todos_line}
            table :todos
                  ^^^^^^
            ...
            table :todos
                  ^^^^^^
      MESSAGE

      assert_raises_with_message(Skyward::Core::BootError, expected) do
        changes([fixtures::Todo, fixtures::List, fixtures::NotedTodo])
      end
    end

    it "creates each table the database doesn't have, with its class's typed columns" do
      assert_equal [migrations::CreateTable.new(klass: fixtures::List, columns: column_types.columns(fixtures::List))],
                   changes([fixtures::List])
    end

    it 'creates each new table after the new tables it references, except itself, and otherwise by name' do
      created = changes([fixtures::Attachment, fixtures::Todo, fixtures::Member, fixtures::List])

      assert_equal(%i[lists members todos attachments], created.map { |change| change.klass.table_name })
    end

    it 'goes on by name when new tables reference each other' do
      second = Class.new(Skyward::ORM::Record) { table :cycle_b }
      first = Class.new(Skyward::ORM::Record) { table :cycle_a }
      first.references :b_id, second
      second.references :a_id, first
      first.attr_reader :id, :b_id
      second.attr_reader :id, :a_id

      assert_equal(%i[cycle_a cycle_b], changes([second, first]).map { |change| change.klass.table_name })
    end

    it 'alters each table that differs from its class after every new table, which it may reference, with its ' \
       'columns and the table it has' do
      todos = table(:todos, %i[id list_id title priority due_on done created_at])
      created, altered = changes([fixtures::NotedTodo, fixtures::Attachment], [todos])

      assert_equal [migrations::CreateTable, :attachments, :todos, column_types.columns(fixtures::NotedTodo), todos],
                   [created.class, created.klass.table_name, altered.klass.table_name, altered.columns, altered.table]
    end

    it 'has nothing for a table that matches its class' do
      assert_empty changes([changed::Owner, changed::Item], items, types: changes_types)
    end

    it 'leaves alone a table with no class, which may only not be loaded' do
      assert_empty changes([changed::Item], items, types: changes_types)
    end

    it "adds a column the table doesn't have" do
      assert_equal [migrations::AddColumn.new(column: column(changed::Added, :pinned))], edits(changed::Added)
    end

    it "writes a new column's own constraints with it, rather than adding them" do
      assert_equal [migrations::AddColumn.new(column: column(changed::Serialed, :serial))], edits(changed::Serialed)
    end

    it "drops a column its class doesn't have" do
      note = item_table.columns.find { |had| had.name == :note }

      assert_equal [migrations::DropColumn.new(column: note)], edits(changed::Dropped)
    end

    it "never drops a generated column its class doesn't declare, or asks if it was renamed" do
      tables = items do |had|
        had.with(columns: had.columns.map { |column| column.name == :note ? column.with(generated: 'title') : column })
      end

      found = edits(changed::Renamed, tables)

      assert_equal [[migrations::AddColumn.new(column: column(changed::Renamed, :remark))], []], [found, asked]
    end

    it 'asks whether a column that went was renamed to a new one of a compatible type, and renames it on yes' do
      yes.push(%i[note remark])
      found = edits(changed::Renamed)

      assert_equal [[%i[items note remark]], [migrations::RenameColumn.new(from: :note, to: :remark)]], [asked, found]
    end

    it "drops one column and adds the other when it wasn't renamed" do
      note = item_table.columns.find { |had| had.name == :note }
      remark = column(changed::Renamed, :remark)

      assert_equal [migrations::DropColumn.new(column: note), migrations::AddColumn.new(column: remark)],
                   edits(changed::Renamed)
    end

    it "doesn't ask about a new column whose type isn't compatible" do
      tables = items do |had|
        had.with(
          columns: had.columns.map do |column|
            column.name == :rank ? column.with(name: :score, type: 'TEXT') : column
          end
        )
      end
      found = edits(changed::Item, tables)

      assert_equal [[], [migrations::DropColumn, migrations::AddColumn]], [asked, found.map(&:class)]
    end

    it "asks about the next new column after a no, but not about one it's renamed to" do
      tables = items { |had| renamed_columns(had, { note: :old_note, title: :old_title }) }
      yes.push(%i[old_title note])
      edits(changed::Item, tables)

      assert_equal [%i[items old_title title], %i[items old_title note]], asked.first(2)
    end

    it "renames a renamed column's constraints, and keeps an index on it" do
      tables = items do |had|
        renamed = renamed_columns(had, { owner_id: :owner })
        renamed.with(
          constraints: had.constraints.map do |constraint|
            next constraint unless constraint.name == 'items_owner_id_fkey'

            constraint.with(name: 'items_owner_fkey', columns: [:owner])
          end,
          indexes: had.indexes.map { |index| index.with(columns: [:owner]) }
        )
      end
      yes.push(%i[owner owner_id])
      found = edits(changed::Item, tables)

      assert_equal [
        migrations::RenameColumn.new(from: :owner, to: :owner_id),
        migrations::RenameConstraint.new(from: 'items_owner_fkey', to: 'items_owner_id_fkey')
      ],
                   found
    end

    it "changes the type of a column whose type isn't compatible, but not one whose type is" do
      tables = items do |had|
        had.with(columns: had.columns.map { |column| column.name == :owner_id ? column.with(type: 'bigint') : column })
      end

      assert_equal [migrations::ChangeType.new(column: :rank, from: 'INTEGER', to: 'TEXT')],
                   edits(changed::Retyped, tables)
    end

    it "drops a column's default before changing its type, and sets the one its class declares after" do
      tables = items do |had|
        had.with(columns: had.columns.map { |column| column.name == :note ? column.with(default: "'old'") : column })
      end

      assert_equal(
        [
          [
            migrations::ChangeDefault.new(column: :note, from: "'old'", to: nil),
            migrations::ChangeType.new(column: :note, from: 'TEXT', to: 'BLOB'),
            migrations::ChangeDefault.new(column: :note, from: nil, to: "x'615c6220c3a9'")
          ],
          [
            migrations::ChangeDefault.new(column: :note, from: "'old'", to: nil),
            migrations::ChangeType.new(column: :note, from: 'TEXT', to: 'BLOB')
          ]
        ],
        [edits(changed::Encoded, tables), edits(changed::EncodedWithoutDefault, tables)]
      )
    end

    it 'leaves a bool, Date or Time column declared BOOLEAN, DATE or DATETIME as it is' do
      connection = Skyward::ORM::Adapters::SQLite.connect(':memory:')
      created = [fixtures::List, fixtures::Todo].map do |klass|
        migrations::CreateTable.new(klass:, columns: column_types.columns(klass))
      end
      sql = migrations::Script.write(created, Skyward::ORM::Adapters::SQLite)
      connection.execute_batch(sql.split("-- down\n").fetch(0))
      declared = { done: 'BOOLEAN', due_on: 'DATE', created_at: 'DATETIME(6)' }
      tables = Skyward::ORM::Adapters::SQLite.tables(connection).map do |table|
        next table unless table.name == :todos

        table.with(columns: table.columns.map { |column| column.with(type: declared.fetch(column.name, column.type)) })
      end

      assert_empty changes([fixtures::List, fixtures::Todo], tables)
    end

    it 'makes a column required, or nullable, as its class says' do
      tables = items do |had|
        had.with(columns: had.columns.map { |column| column.name == :title ? column.with(nullable: true) : column })
      end

      assert_equal [
        migrations::ChangeNullable.new(column: :title, nullable: false),
        migrations::ChangeNullable.new(column: :note, nullable: false)
      ],
                   edits(changed::Required, tables)
    end

    it 'has no type or nullability to compare for an untyped column' do
      untyped = Class.new(Skyward::ORM::Record) do
        table :items
        attr_reader :id, :title
      end
      key = catalog::Constraint.new(
        name: 'items_pkey',
        kind: :primary_key,
        columns: [:id],
        references: nil,
        definition: 'PRIMARY KEY (id)'
      )
      had = table(:items, %i[id title])
      tables = [had.with(columns: had.columns.map { |column| column.with(type: 'BLOB') }, constraints: [key])]

      assert_empty changes([untyped], tables)
    end

    it 'changes a default that differs from the one its class declares, or that it no longer has' do
      tables = items do |had|
        had.with(columns: had.columns.map { |column| column.name == :rank ? column.with(default: '0') : column })
      end

      assert_equal [
        migrations::ChangeDefault.new(column: :status, from: "'open'", to: "'closed'"),
        migrations::ChangeDefault.new(column: :rank, from: '0', to: nil)
      ],
                   edits(changed::Redefaulted, tables)
    end

    it "doesn't compare a generated column's default" do
      tables = items do |had|
        had.with(
          columns: had.columns.map do |column|
            column.name == :status ? column.with(default: nil, generated: "'open'") : column
          end
        )
      end

      assert_empty edits(changed::Item, tables)
    end

    it 'takes a DEFAULT NULL as no default, since PostgreSQL keeps none for it' do
      nulled = changed.item do
        default note: nil
        attr_reader(*changed::COLUMNS)
      end

      assert_empty edits(nulled).grep(migrations::ChangeDefault)
    end

    describe 'for a JSON column' do
      def redefaulted(default)
        columns = [[:id, false, nil], [:settings, false, default], [:payload, true, nil]].map do |name, nullable, had|
          Skyward::ORM::Catalog::Column.new(name:, type: 'TEXT', nullable:, default: had, generated: nil)
        end
        tables = [Skyward::ORM::Catalog::Table.new(name: :webhooks, columns:, indexes: [], constraints: [])]
        changes([MigrationsFixtures::Webhook], tables).flat_map(&:edits).grep(Skyward::ORM::Migrations::ChangeDefault)
      end

      wanted = %('{"retries":3,"it''s":[1.5,null,{"on":true}],"ü":""}')

      it 'compares the default by value, since PostgreSQL respells jsonb' do
        assert_empty redefaulted(%('{"ü": "", "it''s": [1.5, null, {"on": true}], "retries": 3}'))
      end

      it 'changes a default whose value differs' do
        assert_equal [migrations::ChangeDefault.new(column: :settings, from: "'{\"retries\": 4}'", to: wanted)],
                     redefaulted("'{\"retries\": 4}'")
      end

      it "changes a default that's an expression, or isn't JSON" do
        assert_equal(
          [['(json_object())', wanted], ["'nope'", wanted]],
          ['(json_object())', "'nope'"].flat_map do |had|
            redefaulted(had).map do |edit|
              [edit.from, edit.to]
            end
          end
        )
      end
    end

    describe 'for an Array column' do
      def redefaulted(adapter, floats_default)
        columns = column_types.columns(MigrationsFixtures::Shelf).map do |column|
          written = Skyward::ORM::Migrations::Definitions.default(MigrationsFixtures::Shelf, column, adapter)
          Skyward::ORM::Catalog::Column.new(
            name: column.name,
            type: adapter.sql_type(column).to_s.sub('timestamptz', 'timestamp with time zone'),
            nullable: column.nullable,
            default: column.name == :floats ? floats_default : written,
            generated: nil
          )
        end
        tables = [Skyward::ORM::Catalog::Table.new(name: :shelves, columns:, indexes: [], constraints: [])]
        changes = Skyward::ORM::Migrations::Diff.changes(
          [MigrationsFixtures::Shelf], TestDatabase.database(adapter, column_types, tables), rename
        )
        changes.flat_map(&:edits).grep(Skyward::ORM::Migrations::ChangeDefault)
      end

      postgres = Skyward::ORM::Adapters::PostgreSQL
      sqlite = Skyward::ORM::Adapters::SQLite

      it 'compares the default by value, since PostgreSQL respells a float' do
        assert_empty redefaulted(postgres, "'{1e+20,-1.5}'")
      end

      it 'changes a default whose value differs' do
        assert_equal [migrations::ChangeDefault.new(column: :floats, from: "'{1e+20}'", to: "'{1.0e+20,-1.5}'")],
                     redefaulted(postgres, "'{1e+20}'")
      end

      it "changes a default that's an expression, or that the column can't read" do
        assert_equal(
          ['ARRAY[]::double precision[]', "'{x}'", "'nope'", "'5'"],
          [[postgres, 'ARRAY[]::double precision[]'], [postgres, "'{x}'"], [sqlite, "'nope'"], [sqlite, "'5'"]]
            .flat_map { |adapter, had| redefaulted(adapter, had).map(&:from) }
        )
      end
    end

    it "drops a constraint its class doesn't declare, and adds one it does" do
      note_check = catalog::Constraint.new(
        name: 'items_note_check',
        kind: :check,
        columns: [:note],
        references: nil,
        definition: 'CHECK (length("note") <= 500)'
      )

      dropped = migrations::DropConstraint.new(constraint: title_check)
      added = migrations::AddConstraint.new(constraint: note_check)

      assert_equal [[dropped], [added]], [edits(changed::Unchecked), edits(changed::Checked)]
    end

    it 'replaces a unique on other columns, and a reference that does something else ON DELETE' do
      found = [edits(changed::Paired), edits(changed::Restricted)].map do |list|
        list.map { |edit| [edit.class, edit.constraint.definition] }
      end

      assert_equal [
        [[migrations::DropConstraint, 'UNIQUE ("code")'], [migrations::AddConstraint, 'UNIQUE ("owner_id", "code")']],
        [
          [migrations::DropConstraint, 'FOREIGN KEY ("owner_id") REFERENCES "owners" ON DELETE CASCADE'],
          [migrations::AddConstraint, 'FOREIGN KEY ("owner_id") REFERENCES "owners" ON DELETE RESTRICT']
        ]
      ],
                   found
    end

    it 'matches a check by its name and rule, whatever its text and columns' do
      respelled = 'check(LENGTH("title") between 1 and 100)'

      assert_empty edits(
        changed::Item, items { |had| with_title_check(had, columns: %i[title code], definition: respelled) }
      )
    end

    it 'replaces a check whose rule differs, whatever its name and columns' do
      changes = [{}, { columns: %i[title code] }, { name: nil }].map do |change|
        { definition: 'CHECK (length(title) <= 5)', **change }
      end

      assert_equal(
        changes.map do |change|
          [
            migrations::DropConstraint.new(constraint: title_check.with(**change)),
            migrations::AddConstraint.new(constraint: title_check)
          ]
        end,
        changes.map { |change| edits(changed::Item, items { |had| with_title_check(had, **change) }) }
      )
    end

    it 'replaces each check that uses a column whose type changes in place, around the change' do
      postgresql = Skyward::ORM::Adapters::PostgreSQL
      connection = TestDatabase.empty('postgresql').connect
      changes = lambda do |klass|
        database = TestDatabase.database(postgresql, changes_types) { connection }
        migrations::Diff.changes([changed::Owner, klass], database, rename)
      end
      created = migrations::Script.write(changes.call(changed::Weighed), postgresql)
      connection.execute_batch(created.split("-- down\n").fetch(0))

      assert_equal [
        [migrations::DropConstraint] * 2, migrations::ChangeType, [migrations::AddConstraint] * 2
      ].flatten,
                   changes.call(changed::Reweighed).flat_map(&:edits).map(&:class)
    end

    it 'matches a check on a column whose type changes where that rebuilds the table, writing the check again' do
      tables = items do |had|
        had.with(columns: had.columns.map { |column| column.name == :title ? column.with(type: 'BLOB') : column })
      end

      assert_equal [migrations::ChangeType], edits(changed::Item, tables).map(&:class)
    end

    it "renames a foreign key or unique constraint that does what the class's does under another name" do
      names = { 'items_owner_id_fkey' => 'fk_rails_0123456789', 'items_code_key' => 'index_items_on_code' }
      tables = items do |had|
        had.with(
          constraints: had.constraints.map do |constraint|
            constraint.with(name: names.fetch(constraint.name, constraint.name))
          end
        )
      end

      assert_equal [
        migrations::RenameConstraint.new(from: 'fk_rails_0123456789', to: 'items_owner_id_fkey'),
        migrations::RenameConstraint.new(from: 'index_items_on_code', to: 'items_code_key')
      ],
                   edits(changed::Item, tables)
    end

    it "renames the first of two that do what the class's does and drops the other, as it drops one beside its own" do
      fkey = item_table.constraints.find { |constraint| constraint.name == 'items_owner_id_fkey' }
      first, second = %w[fk_rails_first fk_rails_second].map { |name| fkey.with(name:) }
      renamed = items { |had| had.with(constraints: [*(had.constraints - [fkey]), first, second]) }
      named = items { |had| had.with(constraints: [*had.constraints, first]) }

      assert_equal [
        [
          migrations::DropConstraint.new(constraint: second),
          migrations::RenameConstraint.new(from: 'fk_rails_first', to: 'items_owner_id_fkey')
        ],
        [migrations::DropConstraint.new(constraint: first)]
      ],
                   [edits(changed::Item, renamed), edits(changed::Item, named)]
    end

    it "drops a check under another name and adds the class's" do
      tables = items { |had| with_title_check(had, name: 'title_length') }

      assert_equal [
        migrations::DropConstraint.new(constraint: title_check.with(name: 'title_length')),
        migrations::AddConstraint.new(constraint: title_check)
      ],
                   edits(changed::Item, tables)
    end

    it 'matches a constraint with no name, as SQLite can have, by its kind and columns' do
      tables = items { |had| had.with(constraints: had.constraints.map { |constraint| constraint.with(name: nil) }) }

      assert_empty edits(changed::Item, tables)
    end

    it 'keeps an index on the same columns under another name, and replaces one on other columns' do
      tables = items { |had| had.with(indexes: had.indexes.map { |index| index.with(name: 'items_by_owner') }) }
      reindexed = edits(changed::Reindexed).map { |edit| [edit.class, edit.index.name] }
      replaced = [
        [migrations::DropIndex, 'items_owner_id_index'],
        [migrations::AddIndex, 'items_owner_id_status_index']
      ]

      assert_equal [[], replaced], [edits(changed::Item, tables), reindexed]
    end

    it 'leaves alone an index on an expression, with a WHERE, unique, by another method or with INCLUDE' do
      tables = items_with(
        indexes: [
          index('items_lower_title_index', [], 'CREATE INDEX items_lower_title_index ON items (lower(title))'),
          index('items_noted_index', [:id], 'CREATE INDEX items_noted_index ON items (id) WHERE note IS NOT NULL'),
          index('items_title_index', [:title], 'CREATE UNIQUE INDEX items_title_index ON items (title)', unique: true),
          index('items_hashed_index', [:title], 'CREATE INDEX items_hashed_index ON public.items USING hash (title)'),
          index(
            'items_covering_index',
            [:code],
            'CREATE INDEX items_covering_index ON public.items USING btree (code) INCLUDE (title)'
          )
        ]
      )

      assert_empty edits(changed::Item, tables)
    end

    it 'still compares a plain index, however a database writes it, and adds one only a kept index covers' do
      plain = item_table.indexes.fetch(0)
      written = [
        'CREATE INDEX items_owner_id_index ON public.items USING btree (owner_id)',
        'CREATE INDEX IF NOT EXISTS "items_owner_id_index" ON "main"."items" ("owner_id")'
      ]
      matched = written.map do |definition|
        edits(changed::Item, items { |had| had.with(indexes: [plain.with(definition:)]) })
      end
      covering = index(
        'items_owner_title_index',
        [:owner_id],
        'CREATE INDEX items_owner_title_index ON items (owner_id, lower(title))'
      )
      covered = edits(changed::Item, items { |had| had.with(indexes: [covering]) })

      assert_equal [[[], []], [migrations::AddIndex.new(index: plain)]], [matched, covered]
    end

    it 'leaves alone a check on no column or on more than one, and a foreign key on more than one column or to a ' \
       "column that isn't its table's primary key" do
      tables = items_with(
        constraints: [
          constraint('items_true_check', :check, [], 'CHECK (1 = 1)'),
          constraint(nil, :check, %i[rank title], 'CHECK (rank < length(title))'),
          constraint(
            'items_owner_title_fkey',
            :foreign_key,
            %i[owner_id title],
            'FOREIGN KEY (owner_id, title) REFERENCES owners (id, name)',
            :owners
          ),
          constraint('items_code_fkey', :foreign_key, [:code], 'FOREIGN KEY (code) REFERENCES owners(name)', :owners),
          constraint('items_gone_fkey', :foreign_key, [:note], 'FOREIGN KEY (note) REFERENCES gone (id)', :gone)
        ]
      )

      assert_empty edits(changed::Item, tables)
    end

    it "still compares a foreign key that names its table's primary key" do
      named = ['REFERENCES owners(id) ON DELETE CASCADE', 'REFERENCES "public"."owners" ("id") ON DELETE CASCADE']
      found = named.map do |references|
        tables = items do |had|
          had.with(
            constraints: had.constraints.map do |constraint|
              next constraint unless constraint.kind == :foreign_key

              constraint.with(definition: "FOREIGN KEY (owner_id) #{references}")
            end
          )
        end
        edits(changed::Restricted, tables).map(&:class)
      end

      assert_equal [[migrations::DropConstraint, migrations::AddConstraint]] * 2, found
    end

    it 'keeps on the change what the table keeps, for a rebuild' do
      expression = index('items_lower_title_index', [], 'CREATE INDEX items_lower_title_index ON items (lower(title))')
      pair = constraint(nil, :check, %i[rank title], 'CHECK (rank < length(title))')
      change = changes(
        [changed::Owner, changed::Unchecked],
        items_with(indexes: [expression], constraints: [pair]),
        types: changes_types
      ).fetch(0)

      assert_equal [[expression], [pair], [migrations::DropConstraint]],
                   [change.kept_indexes, change.kept_constraints, change.edits.map(&:class)]
    end

    {
      'sqlite' => [],
      'postgresql' => [
        'CREATE INDEX items_hashed_index ON items USING hash (title)',
        'CREATE INDEX items_covering_index ON items (code) INCLUDE (title)'
      ]
    }.each do |kind, only|
      it "leaves alone what Item can't declare on #{kind}, as the database reads it back" do
        constraints = [
          'CONSTRAINT items_pair_check CHECK (rank < length(title))',
          'CONSTRAINT items_true_check CHECK (1 = 1)',
          'CONSTRAINT items_owner_title_fkey FOREIGN KEY (owner_id, title) REFERENCES owners (id, name)',
          'CONSTRAINT items_code_fkey FOREIGN KEY (code) REFERENCES owners (name)'
        ]
        sql = [
          'CREATE INDEX items_lower_title_index ON items (lower(title))',
          'CREATE INDEX items_noted_index ON items (id) WHERE note IS NOT NULL',
          'CREATE UNIQUE INDEX items_title_index ON items (title)',
          *only
        ]
        database = made(kind, constraints, sql.map { |statement| "#{statement};\n" }.join)

        assert_empty Skyward::ORM::Migrations::Diff.changes([changed::Owner, changed::Item], database, rename)
      end
    end

    it 'drops what a column has before the column, and adds what a column needs after it' do
      extra = catalog::Constraint.new(
        name: nil,
        kind: :check,
        columns: [:code],
        references: nil,
        definition: "CHECK (code <> '')"
      )
      gone = catalog::Column.new(name: :gone, type: 'TEXT', nullable: true, default: nil, generated: nil)
      changed_columns = { title: { nullable: true }, rank: { default: '0' } }
      tables = items do |had|
        had.with(
          columns: [*had.columns.map { |column| column.with(**changed_columns.fetch(column.name, {})) }, gone],
          constraints: [*had.constraints.reject { |constraint| constraint.name == 'items_title_check' }, extra],
          indexes: had.indexes.map { |index| index.with(columns: [:code]) }
        )
      end
      yes.push(%i[note remark])

      assert_equal [
        migrations::DropIndex, migrations::DropConstraint, migrations::DropColumn, migrations::RenameColumn,
        migrations::ChangeNullable, migrations::ChangeDefault, migrations::AddConstraint, migrations::AddIndex
      ],
                   edits(changed::Renamed, tables).map(&:class)
    end

    it "finds nothing to change once PostgreSQL has run the README's create_todos, and add_notes_to_todos undone" do
      readme = File.read(File.expand_path('../../../../README.md', __dir__))
      create_todos, add_notes = %w[create_todos add_notes_to_todos].map do |name|
        readme[%r{^-- db/migrate/\d+_#{name}\.sql\n(.*?)^```}m, 1].to_s.split("-- down\n")
      end
      types = Skyward::ORM::Tables::ColumnTypes.new(readers.fetch('tables'))
      postgresql = Skyward::ORM::Adapters::PostgreSQL
      connection = TestDatabase.empty('postgresql').connect
      matches = lambda do
        Skyward::ORM::Migrations::Diff.changes(
          [TablesFixtures::Todo], TestDatabase.database(postgresql, types) { connection }, ->(*) { true }
        )
      end
      connection.execute('CREATE TABLE lists (id bigint PRIMARY KEY)')
      connection.execute_batch(create_todos.fetch(0))
      created = matches.call
      connection.execute_batch(add_notes.fetch(0))
      notes = postgresql.tables(connection).find { |table| table.name == :todos }&.columns&.last
      connection.execute_batch(add_notes.fetch(1))

      expected = catalog::Column.new(name: :notes, type: 'text', nullable: true, default: nil, generated: nil)

      assert_equal [[], expected, []], [created, notes, matches.call]
    end

    it 'finds nothing to change once PostgreSQL has read back a default it was given as SQL with a cast' do
      postgresql = Skyward::ORM::Adapters::PostgreSQL
      connection = TestDatabase.empty('postgresql').connect
      matches = lambda do
        migrations::Diff.changes(
          [fixtures::Crate], TestDatabase.database(postgresql, column_types) { connection }, rename
        )
      end
      connection.execute(<<~SQL)
        CREATE TABLE crates (
          id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, tags text[] NOT NULL, labels text[] NOT NULL,
          kind text NOT NULL
        )
      SQL
      redefaulted = matches.call
      connection.execute_batch(migrations::Script.write(redefaulted, postgresql).split("-- down\n").fetch(0))
      expected = { tags: "'{}'::text[]", labels: "'{}'::text[]", kind: "'normal'::text" }.map do |column, to|
        migrations::ChangeDefault.new(column:, from: nil, to:)
      end

      assert_equal [expected, []], [redefaulted.flat_map(&:edits), matches.call]
    end
  end

  describe '.kept' do
    def kept(tables)
      item = ChangesFixtures::Item
      Skyward::ORM::Migrations::Diff.kept(
        item, changes_types.columns(item), tables.find { |table| table.name == :items }, tables
      )
    end

    it "has the indexes and constraints the table has that the class can't declare" do
      expression = index('items_lower_title_index', [], 'CREATE INDEX items_lower_title_index ON items (lower(title))')
      pair = constraint(nil, :check, %i[rank title], 'CHECK (rank < length(title))')

      assert_equal [[expression], [pair]], kept(items_with(indexes: [expression], constraints: [pair]))
    end

    it "doesn't keep a check whose name the class declares, whatever its rule and columns" do
      tables = items { |had| with_title_check(had, columns: %i[title code], definition: 'CHECK (title <> code)') }

      assert_equal [[], []], kept(tables)
    end
  end
end
