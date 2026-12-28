# frozen_string_literal: true

require 'test_helper'
require_relative '../../../../fixtures/migrations/migrations_fixtures'

describe Skyward::ORM::CLI::Scaffold::Source do
  source = Skyward::ORM::CLI::Scaffold::Source
  catalog = Skyward::ORM::Catalog
  postgresql = Skyward::ORM::Adapters::PostgreSQL
  sqlite = Skyward::ORM::Adapters::SQLite

  define_method(:column) do |name, type, nullable: false, default: nil, generated: nil|
    catalog::Column.new(name:, type:, nullable:, default:, generated:)
  end

  define_method(:constraint) do |name, kind, columns, definition, references: nil|
    catalog::Constraint.new(name:, kind:, columns:, references:, definition:)
  end

  define_method(:index) do |name, columns, definition, unique: false|
    catalog::Index.new(name:, columns:, unique:, definition:)
  end

  define_method(:table) do |name, columns, constraints: [], indexes: [], key: :id|
    primary_key = constraint("#{name}_pkey", :primary_key, [key], "PRIMARY KEY (#{key})")
    catalog::Table.new(name:, columns:, indexes:, constraints: [primary_key, *constraints])
  end

  define_method(:lists) { table(:lists, [column(:id, 'bigint'), column(:name, 'text')]) }

  define_method(:sections) do |columns = [], adapter: postgresql, classes: [], **keys|
    todos = table(:todos, [column(:id, 'bigint'), *columns], **keys)
    head, fields, rest = source.text(todos, [lists, todos], adapter, classes).delete_suffix("end\n").split("\n\n")
    [head.lines.drop(2), fields.lines.drop(1), rest.to_s.lines].map { |lines| lines.join.chomp }
  end

  def comments(...) = sections(...).fetch(0)

  def fields(...) = sections(...).fetch(1)

  def declarations(...) = sections(...).fetch(2)

  def default_value(type, default, **)
    fields([column(:value, type, default:)], **)[/ default: (.*)$/, 1]
  end

  describe '.text' do
    it "writes the README's Todo from the table PostgreSQL reads, its checks as PostgreSQL rewrites them" do
      todos = table(
        :todos,
        [
          column(:id, 'bigint'),
          column(:list_id, 'bigint'),
          column(:title, 'text'),
          column(:priority, 'text', default: "'normal'"),
          column(:due_on, 'date', nullable: true),
          column(:done, 'boolean', default: 'false'),
          column(:created_at, 'timestamp with time zone', default: 'now()')
        ],
        constraints: [
          constraint(
            'todos_list_id_fkey',
            :foreign_key,
            [:list_id],
            'FOREIGN KEY (list_id) REFERENCES lists(id) ON DELETE CASCADE',
            references: :lists
          ),
          constraint(
            'todos_priority_check',
            :check,
            [:priority],
            "CHECK ((priority = ANY (ARRAY['low'::text, 'normal'::text, 'high'::text])))"
          ),
          constraint('todos_title_check', :check, [:title], 'CHECK (((length(title) >= 1) AND (length(title) <= 200)))')
        ],
        indexes: [
          index(
            'todos_list_id_done_index',
            %i[list_id done],
            'CREATE INDEX todos_list_id_done_index ON public.todos USING btree (list_id, done)'
          )
        ]
      )
      expected = <<~RUBY
        class Todo < Skyward::ORM::Record
          table :todos

          field :id, :integer, description: 'TODO'
          field :list_id, :integer, description: 'TODO', references: MigrationsFixtures::List, on_delete: :cascade
          field :title, :string, description: 'TODO'
          field :priority, enum(:low, :normal, :high), description: 'TODO', default: :normal
          field :due_on, nullable(:date), description: 'TODO'
          field :done, :boolean, description: 'TODO', default: false
          field :created_at, :time, description: 'TODO', default: Skyward.sql('now()')

          check :title, Skyward.sql('((length(title) >= 1) AND (length(title) <= 200))')
          index :list_id, :done
        end
      RUBY

      assert_equal expected, source.text(todos, [lists, todos], postgresql, [MigrationsFixtures::List])
    end

    it "comments on what the class can't declare below table, as what skyward migration will keep" do
      columns = [column(:list_id, 'bigint'), column(:list_name, 'text'), column(:a, 'bigint'), column(:b, 'bigint')]
      constraints = [
        constraint(
          'todos_list_fkey',
          :foreign_key,
          %i[list_id list_name],
          'FOREIGN KEY (list_id, list_name) REFERENCES lists(id, name)',
          references: :lists
        ),
        constraint(
          'todos_list_name_fkey',
          :foreign_key,
          [:list_name],
          'FOREIGN KEY (list_name) REFERENCES lists(name)',
          references: :lists
        ),
        constraint('todos_check', :check, %i[a b], 'CHECK ((a > b))'),
        constraint(nil, :check, [], 'CHECK (true)')
      ]
      indexes = [
        index('todos_lower_idx', [], 'CREATE INDEX todos_lower_idx ON public.todos USING btree (lower(list_name))'),
        index('todos_a_idx', [:a], 'CREATE INDEX todos_a_idx ON public.todos USING btree (a) WHERE (b > 0)'),
        index('todos_b_idx', [:b], 'CREATE INDEX todos_b_idx ON public.todos USING hash (b)'),
        index('todos_b_desc_idx', [:b], 'CREATE INDEX todos_b_desc_idx ON public.todos USING btree (b DESC)')
      ]
      expected = <<~RUBY.chomp
        # `skyward migration` will keep these as they are, since a table class can't declare them:
        #   CONSTRAINT todos_list_fkey FOREIGN KEY (list_id, list_name) REFERENCES lists(id, name)
        #   CONSTRAINT todos_list_name_fkey FOREIGN KEY (list_name) REFERENCES lists(name)
        #   CONSTRAINT todos_check CHECK ((a > b))
        #   CHECK (true)
        #   CREATE INDEX todos_lower_idx ON public.todos USING btree (lower(list_name))
        #   CREATE INDEX todos_a_idx ON public.todos USING btree (a) WHERE (b > 0)
        #   CREATE INDEX todos_b_idx ON public.todos USING hash (b)
        #   CREATE INDEX todos_b_desc_idx ON public.todos USING btree (b DESC)
      RUBY

      assert_equal expected.gsub(/^/, '  '), comments(columns, constraints:, indexes:)
    end

    it 'comments every line of a definition that spans several, as SQLite keeps one written so, and as PostgreSQL ' \
       'keeps a string holding a newline' do
      columns = [column(:a, 'text'), column(:b, 'text')]
      sqlite_body = comments(
        columns,
        adapter: sqlite,
        constraints: [constraint(nil, :check, %i[a b], "CHECK (a IS NOT NULL\n    OR b IS NOT NULL)")],
        indexes: [index('todos_open', [:a], "CREATE INDEX todos_open ON todos (a)\n  WHERE b IS NULL")]
      )
      postgresql_body = comments(
        columns,
        constraints: [constraint('todos_check', :check, %i[a b], "CHECK (((a <> 'x\ny'::text) OR (b IS NULL)))")],
        indexes: [
          index(
            'todos_expr_idx',
            [],
            "CREATE INDEX todos_expr_idx ON public.todos USING btree ((((a || '\n'::text) || b)))"
          )
        ]
      )
      expected = [<<~RUBY.chomp, <<~RUBY.chomp].map { |lines| lines.gsub(/^/, '  ') }
        # `skyward migration` will keep these as they are, since a table class can't declare them:
        #   CHECK (a IS NOT NULL
        #       OR b IS NOT NULL)
        #   CREATE INDEX todos_open ON todos (a)
        #     WHERE b IS NULL
      RUBY
        # `skyward migration` will keep these as they are, since a table class can't declare them:
        #   CONSTRAINT todos_check CHECK (((a <> 'x
        #   y'::text) OR (b IS NULL)))
        #   CREATE INDEX todos_expr_idx ON public.todos USING btree ((((a || '
        #   '::text) || b)))
      RUBY

      assert_equal expected, [sqlite_body, postgresql_body]
    end

    it "comments on a foreign key to a table it isn't given, as one the class can't declare" do
      reference = constraint(
        'todos_a_fkey',
        :foreign_key,
        [:a],
        'FOREIGN KEY (a) REFERENCES users(id)',
        references: :users
      )
      expected = <<~RUBY.chomp
        # `skyward migration` will keep these as they are, since a table class can't declare them:
        #   CONSTRAINT todos_a_fkey FOREIGN KEY (a) REFERENCES users(id)
      RUBY

      assert_equal expected.gsub(/^/, '  '), comments([column(:a, 'bigint')], constraints: [reference])
    end

    it "comments on a column's second reference, which a field can't declare" do
      constraints = %w[one two].map do |name|
        constraint(name, :foreign_key, [:a], 'FOREIGN KEY (a) REFERENCES lists(id)', references: :lists)
      end
      expected = <<~RUBY.chomp
        # `skyward migration` will drop these, since a field references one table:
        #   CONSTRAINT two FOREIGN KEY (a) REFERENCES lists(id)
      RUBY

      assert_equal expected.gsub(/^/, '  '), comments([column(:a, 'bigint')], constraints:)
    end

    it 'declares a primary key other than id' do
      todos = table(:todos, [column(:code, 'text')], key: :code)

      assert_includes source.text(todos, [todos], postgresql, []), "  table :todos\n  primary_key :code\n"
    end

    it 'declares a reference with no on_delete: for NO ACTION, or none' do
      constraints = [
        constraint(
          'todos_a_fkey',
          :foreign_key,
          [:a],
          'FOREIGN KEY (a) REFERENCES lists(id) ON DELETE NO ACTION',
          references: :lists
        ),
        constraint('todos_b_fkey', :foreign_key, [:b], 'FOREIGN KEY (b) REFERENCES lists', references: :lists)
      ]

      expected = %w[a b].map do |name|
        "  field :#{name}, :integer, description: 'TODO', references: MigrationsFixtures::List"
      end

      assert_equal expected.join("\n"),
                   fields([column(:a, 'bigint'), column(:b, 'bigint')], constraints:, classes: [MigrationsFixtures::List])
    end

    it 'reads on_delete: from ON DELETE' do
      constraints = ['RESTRICT', 'SET NULL', 'SET DEFAULT'].map do |action|
        constraint(
          'todos_a_fkey',
          :foreign_key,
          [:a],
          "FOREIGN KEY (a) REFERENCES lists(id) ON DELETE #{action}",
          references: :lists
        )
      end
      declared = constraints.map do |reference|
        fields([column(:a, 'bigint')], constraints: [reference], classes: [MigrationsFixtures::List])
      end

      expected = %w[restrict set_null set_default].map do |action|
        "  field :a, :integer, description: 'TODO', references: MigrationsFixtures::List, on_delete: :#{action}"
      end

      assert_equal expected, declared
    end

    it 'names a table no loaded class declares as scaffold would, and says to scaffold it too' do
      reference = constraint('todos_a_fkey', :foreign_key, [:a], 'FOREIGN KEY (a) REFERENCES lists', references: :lists)

      assert_equal "  # lists has no class yet. Scaffold it too: skyward scaffold lists\n  " \
                   "field :a, :integer, description: 'TODO', references: List",
                   fields([column(:a, 'bigint')], constraints: [reference])
    end

    it 'names the class itself for a reference to its own table' do
      reference = constraint(
        'todos_a_fkey',
        :foreign_key,
        [:a],
        'FOREIGN KEY (a) REFERENCES todos(id)',
        references: :todos
      )

      assert_equal "  field :a, :integer, description: 'TODO', references: Todo",
                   fields([column(:a, 'bigint')], constraints: [reference])
    end

    it 'declares a unique constraint, and a unique index as one, saying skyward migration will keep it too' do
      columns = [column(:a, 'text'), column(:b, 'text')]
      constraints = [constraint('todos_a_b_key', :unique, %i[a b], 'UNIQUE (a, b)')]
      indexes = [index('todos_b', [:b], 'CREATE UNIQUE INDEX todos_b ON todos ("b")', unique: true)]
      expected = <<~RUBY.chomp
        unique :a, :b
        # `skyward migration` will add a unique constraint on the same columns as the index todos_b, and keep the index.
        unique :b
      RUBY

      assert_equal expected.gsub(/^/, '  '), declarations(columns, adapter: sqlite, constraints:, indexes:)
    end

    it "comments every line of a unique index's name that holds a newline" do
      indexes = [index(
        "todos\nb",
        [:b],
        %(CREATE UNIQUE INDEX "todos\nb" ON public.todos USING btree (b)),
        unique: true
      )]
      expected = <<~RUBY.chomp
        # `skyward migration` will add a unique constraint on the same columns as the index todos
        # b, and keep the index.
        unique :b
      RUBY

      assert_equal expected.gsub(/^/, '  '), declarations([column(:b, 'text')], indexes:)
    end

    it 'declares a check on one column, holding its expression, and an index on columns' do
      constraints = [constraint(nil, :check, [:a], 'CHECK (length(a) BETWEEN 1 AND 200)')]
      indexes = [index('todos_a', [:a], 'CREATE INDEX todos_a ON todos(a)')]

      assert_equal "  check :a, Skyward.sql('length(a) BETWEEN 1 AND 200')\n  index :a",
                   declarations([column(:a, 'TEXT')], adapter: sqlite, constraints:, indexes:)
    end

    it 'puts one argument on each line when a field is wider than 120 characters' do
      expected = <<~RUBY.chomp
        field(
          :value,
          :string,
          description: 'TODO',
          default: '#{'a' * 80}'
        )
      RUBY

      assert_equal expected.gsub(/^/, '  '), fields([column(:value, 'text', default: "'#{'a' * 80}'")])
    end

    it 'comments on each type the database has no column type for' do
      expected = <<~RUBY.chomp
        # total is inet, which has no column type, so it's untyped.
        field :total, :untyped, description: 'TODO'
        # meta is inet, which has no column type, so it's untyped.
        field :meta, :untyped, description: 'TODO'
      RUBY

      assert_equal expected.gsub(/^/, '  '), fields([column(:total, 'inet'), column(:meta, 'inet', nullable: true)])
    end

    it 'says a column SQLite declares with no type has none, and comments every line of a type that spans several' do
      expected = <<~RUBY.chomp
        # x has no SQL type, so it's untyped.
        field :x, :untyped, description: 'TODO'
        # y is FOO(
        # 1), which has no column type, so it's untyped.
        field :y, :untyped, description: 'TODO'
      RUBY

      assert_equal expected.gsub(/^/, '  '), fields([column(:x, ''), column(:y, "FOO(\n1)")], adapter: sqlite)
    end

    it 'types each column the adapter reads, nullable or not' do
      columns = [column(:a, 'BOOLEAN', nullable: true), column(:b, 'DATE'), column(:c, 'DATETIME(6)', nullable: true)]
      expected = <<~RUBY.chomp
        field :a, nullable(:boolean), description: 'TODO'
        field :b, :date, description: 'TODO'
        field :c, nullable(:time), description: 'TODO'
      RUBY

      assert_equal expected.gsub(/^/, '  '), fields(columns, adapter: sqlite)
    end

    it 'types a PostgreSQL array as a list of the type that reads its elements' do
      types = ['bigint[]', 'integer[]', 'real[]', 'numeric(10,2)[]', 'text[]', 'character varying(10)[]', 'uuid[]',
               'boolean[]', 'date[]', 'timestamp(3) with time zone[]']
      typed = types.map { |type| fields([column(:value, type)])[/\[.*\]/] }
      expected = %w[[:integer] [:integer] [:float] [:decimal] [:string] [:string] [:string] [:boolean] [:date] [:time]]

      assert_equal expected, typed
    end

    it 'types a nullable PostgreSQL array as a nullable list' do
      assert_equal "  field :tags, nullable([:string]), description: 'TODO'",
                   fields([column(:tags, 'text[]', nullable: true)])
    end

    it "leaves a PostgreSQL array untyped when a list can't hold its elements' type" do
      expected = <<~RUBY.chomp
        # keys is bytea[], which has no column type, so it's untyped.
        field :keys, :untyped, description: 'TODO'
      RUBY

      assert_equal expected.gsub(/^/, '  '), fields([column(:keys, 'bytea[]')])
    end

    it 'types a text column with a check that lists only strings as an enum, as SQLite keeps it, and leaves the ' \
       'check to the type' do
      columns = [column(:status, 'TEXT', nullable: true)]
      constraints = [constraint(nil, :check, [:status], "CHECK (status IN ('to do', 'it''s done'))")]

      assert_equal ['', %(  field :status, nullable(enum(:'to do', :"it's done")), description: 'TODO'), ''],
                   sections(columns, adapter: sqlite, constraints:)
    end

    it 'types a varchar column with a check that lists only strings as an enum, as PostgreSQL rewrites it' do
      check = "CHECK (((kind)::text = ANY ((ARRAY['a'::character varying, 'b'::character varying])::text[])))"
      constraints = [constraint('todos_kind_check', :check, [:kind], check)]

      assert_equal "  field :kind, enum(:a, :b), description: 'TODO'",
                   fields([column(:kind, 'character varying(10)')], constraints:)
    end

    it "keeps as a check one that lists more than strings, or is on a column that isn't text" do
      constraints = [
        constraint('todos_a_check', :check, [:a], "CHECK ((a = ANY (ARRAY['x'::text, NULL::text])) OR (a IS NULL))"),
        constraint('todos_b_check', :check, [:b], "CHECK ((b = ANY (ARRAY['x'::citext])))")
      ]

      expected = <<~RUBY.chomp
        check :a, Skyward.sql("(a = ANY (ARRAY['x'::text, NULL::text])) OR (a IS NULL)")
        check :b, Skyward.sql("(b = ANY (ARRAY['x'::citext]))")
      RUBY

      assert_equal expected.gsub(/^/, '  '), declarations([column(:a, 'text'), column(:b, 'citext')], constraints:)
    end

    it "writes a generated column's expression as its default, so insert doesn't need it" do
      assert_equal "  field :slug, :string, description: 'TODO', default: Skyward.sql('lower(title)')",
                   fields([column(:slug, 'text', generated: 'lower(title)')]).lines.last
    end

    it 'writes no default for NULL' do
      assert_nil default_value('text', 'NULL')
    end

    it "writes a literal default as the value the column's type reads" do
      defaults = [
        ['bigint', '-1'], ['double precision', '1.5'], ['real', '0'], ['text', "'it''s'"], ['uuid', "'x'"],
        ['boolean', 'true'], ['date', "'2026-01-01'"], ['inet', "'::1'"], ['numeric', '1.5'], ['numeric', '-2.0']
      ].map { |type, default| default_value(type, default) }

      expected = ['-1', '1.5', '0', %("it's"), "'x'", 'true', 'Date.new(2026, 1, 1)', "'::1'", "BigDecimal('1.5')",
                  "BigDecimal('-2.0')"]

      assert_equal expected, defaults
    end

    it "reads SQLite's 0 and 1 as false and true" do
      assert_equal(%w[false true], %w[0 1].map { |default| default_value('BOOLEAN', default, adapter: sqlite) })
    end

    it 'writes a decimal SQLite keeps as its adapter encodes one as a BigDecimal' do
      defaults = ["'1.5'", "'-2.0'", "'Infinity'"].map do |default|
        default_value('TEXT COLLATE decimal', default, adapter: sqlite)
      end

      assert_equal ["BigDecimal('1.5')", "BigDecimal('-2.0')", "BigDecimal('Infinity')"], defaults
    end

    it "writes a bytes literal as the String it holds, as each adapter's catalog keeps one" do
      defaults = [['bytea', "'\\xff00'", postgresql], ['BLOB', "x'ff00'", sqlite], ['BLOB', "x''", sqlite]]
                 .map { |type, default, adapter| default_value(type, default, adapter:) }

      assert_equal ['"\\xFF\\x00"', '"\\xFF\\x00"', "''"], defaults
    end

    it 'writes a time SQLite keeps as its adapter encodes one as a Time' do
      defaults = ["'2026-01-02 03:04:05.000000'", "'2026-01-02 03:04:05.123456'"].map do |default|
        default_value('DATETIME', default, adapter: sqlite)
      end

      assert_equal ['Time.utc(2026, 1, 2, 3, 4, 5)', 'Time.utc(2026, 1, 2, 3, 4, 5, 123456)'], defaults
    end

    it "writes an enum's default as a Symbol" do
      check = constraint(nil, :check, [:a], "CHECK (a IN ('low', 'high'))")

      assert_includes fields([column(:a, 'TEXT', default: "'low'")], adapter: sqlite, constraints: [check]),
                      ', default: :low'
    end

    it 'writes a symbol that needs quoting in single quotes' do
      check = constraint(nil, :check, [:a], "CHECK (a IN ('two words', 'one'))")

      assert_includes fields([column(:a, 'TEXT', default: "'two words'")], adapter: sqlite, constraints: [check]),
                      ", default: :'two words'"
    end

    it "writes an enum's default that isn't a quoted string as SQL" do
      check = constraint(nil, :check, [:a], "CHECK (a IN ('low', 'high'))")

      columns = [column(:a, 'TEXT', default: "(lower('LOW'))")]

      assert_includes fields(columns, adapter: sqlite, constraints: [check]), %(, default: Skyward.sql("lower('LOW')"))
    end

    it "writes any other default as SQL, without the parentheses SQLite's adapter puts back" do
      defaults = [
        ['timestamp with time zone', 'now()', postgresql], ['integer', "nextval('todos_id_seq'::regclass)", postgresql],
        ['numeric(10,2)', '1.10', postgresql], ['date', 'CURRENT_DATE', postgresql],
        ['date', "'2026-02-30'", postgresql], ['boolean', "'t'", postgresql], ['jsonb', "'{}'", postgresql],
        ['text[]', "'{}'", postgresql], ['DATETIME', '(CURRENT_TIMESTAMP)', sqlite], ['TEXT', "('a' || 'b')", sqlite]
      ].map { |type, default, adapter| default_value(type, default, adapter:) }
      expected = [
        %(Skyward.sql('now()')), %(Skyward.sql("nextval('todos_id_seq'::regclass)")), %(Skyward.sql('1.10')),
        %(Skyward.sql('CURRENT_DATE')), %(Skyward.sql("'2026-02-30'")), %(Skyward.sql("'t'")),
        %(Skyward.sql("'{}'")), %(Skyward.sql("'{}'")), %(Skyward.sql('CURRENT_TIMESTAMP')),
        %(Skyward.sql("'a' || 'b'"))
      ]

      assert_equal expected, defaults
    end

    it 'writes a literal SQLite keeps that no value writes back the same as the value it reads as, ' \
       "reading 010 as SQLite's 10 rather than Ruby's octal 8, and saying skyward migration will rewrite it once" do
      columns = [
        column(:a, 'NUMERIC', default: '1.50'),
        column(:b, 'BOOLEAN', default: 'TRUE'),
        column(:c, 'DATETIME', default: "'2026-01-02 03:04:05'"),
        column(:d, 'INTEGER', default: '010'),
        column(:e, 'TEXT COLLATE decimal', default: '-1.50'),
        column(:f, 'TEXT', default: "'x'"),
        column(:g, 'BLOB', default: "X'6F6B'")
      ]
      expected = <<~RUBY.chomp
        # `skyward migration` will rewrite these defaults once, as the values below, since SQLite keeps each as it was written: a, b, c, d, e, g
      RUBY
      defaults = ['1.5', 'true', 'Time.utc(2026, 1, 2, 3, 4, 5)', '10', "BigDecimal('-1.5')", "'x'", "'ok'"]
      commented, written = sections(columns, adapter: sqlite)

      assert_equal [expected.gsub(/^/, '  '), defaults], [commented, written.scan(/ default: (.*)$/).flatten]
    end

    it "comments on a literal SQLite keeps that no value of its column's type reads, as what skyward migration " \
       'will drop' do
      columns = [
        column(:a, 'DATETIME', default: "'2026-02-30 03:04:05.000000'"),
        column(:b, 'INTEGER', default: "'x'"),
        column(:c, 'TEXT COLLATE decimal', default: "'NaN'"),
        column(:d, 'TEXT COLLATE decimal', default: "'x'"),
        column(:e, 'TEXT', default: "'x'"),
        column(:f, 'BLOB', default: "'\\x61'")
      ]
      expected = <<~RUBY.chomp
        # `skyward migration` will drop these defaults, since no value of the column's type reads as them:
        #   a DEFAULT '2026-02-30 03:04:05.000000'
        #   b DEFAULT 'x'
        #   c DEFAULT 'NaN'
        #   d DEFAULT 'x'
        #   f DEFAULT '\\x61'
      RUBY
      commented, written = sections(columns, adapter: sqlite)

      assert_equal [expected.gsub(/^/, '  '), ["'x'"]], [commented, written.scan(/ default: (.*)$/).flatten]
    end
  end

  describe '.class_name' do
    it "camel-cases the table's name, dropping a trailing s, ies for y and sses for ss, and keeping ss" do
      names = %i[todos order_items categories addresses glass].map { |table| source.class_name(table) }

      assert_equal %w[Todo OrderItem Category Address Glass], names
    end
  end
end
