# frozen_string_literal: true

require 'test_helper'
require 'sqlite3'
require 'tmpdir'

describe Skyward::ORM::Adapters::SQLite do
  sqlite = Skyward::ORM::Adapters::SQLite
  catalog = Skyward::ORM::Catalog

  schema = <<~SQL
    CREATE TABLE lists (
      id INTEGER PRIMARY KEY,
      name TEXT NOT NULL CONSTRAINT lists_name_key UNIQUE,
      slug TEXT
    );
    CREATE UNIQUE INDEX lists_slug_index ON lists (lower(slug));
    CREATE TABLE todos (
      id INTEGER PRIMARY KEY,
      list_id INTEGER NOT NULL CONSTRAINT todos_list_id_fkey REFERENCES lists ON DELETE RESTRICT,
      title varchar(200) NOT NULL CONSTRAINT todos_title_check CHECK (length(title) > 0),
      done INTEGER NOT NULL DEFAULT 0 CHECK (done IN (0, 1)),
      code TEXT
    );
    CREATE UNIQUE INDEX todos_code_index ON todos (code);
    CREATE INDEX todos_list_id_done_index ON todos (list_id, done);
    INSERT INTO lists (id, name, slug) VALUES (1, 'Home', 'home');
    INSERT INTO todos (list_id, title, code) VALUES (1, 'Buy milk', 'milk');
  SQL

  let(:connection) { sqlite.connect(':memory:').tap { |connection| connection.execute_batch(schema) } }
  let(:tables) { sqlite.tables(connection) }

  def in_file
    Dir.mktmpdir { |directory| yield File.join(directory, 'todos.db') }
  end

  def violation(sql, table, tables = self.tables)
    connection.execute(sql)
  rescue StandardError => e
    Skyward::ORM::Adapters::SQLite.violation(e, tables, table)
  end

  def violation_of(kind, constraint, columns, message)
    Skyward::ORM::Violation.new(kind:, constraint:, columns:, message:)
  end

  describe '.driver' do
    it 'is the sqlite3 gem' do
      assert_equal 'sqlite3', sqlite.driver
    end
  end

  describe '.adapter_name' do
    it 'is :sqlite' do
      assert_equal :sqlite, sqlite.adapter_name
    end
  end

  describe '.connect' do
    it "waits on another connection's lock while the thread holding it runs" do
      in_file do |path|
        holder = sqlite.connect(path)
        holder.execute('CREATE TABLE todos (title TEXT)')
        holder.execute('BEGIN IMMEDIATE')
        writer = Thread.new { sqlite.connect(path).execute("INSERT INTO todos VALUES ('Milk')") }
        Thread.pass while writer.status == 'run'
        holder.execute('COMMIT')
        writer.join

        assert_equal [['Milk']], holder.execute('SELECT title FROM todos')
      end
    end

    it 'turns foreign keys on' do
      assert_equal [[1]], sqlite.connect(':memory:').execute('PRAGMA foreign_keys')
    end

    describe 'the write-ahead log' do
      def modes_of(connection)
        ['PRAGMA journal_mode', 'PRAGMA synchronous'].map { |sql| connection.execute(sql).dig(0, 0) }
      end

      it "leaves a file it can't write to in the mode it's in" do
        in_file do |path|
          SQLite3::Database.new(path) { |database| database.execute('CREATE TABLE todos (title TEXT)') }
          File.chmod(0o444, path)

          assert_equal ['delete', 2], modes_of(sqlite.connect(path))
        end
      end

      it "leaves a file another connection is writing to in the mode it's in" do
        in_file do |path|
          SQLite3::Database.new(path) do |writer|
            writer.execute('CREATE TABLE todos (title TEXT)')
            writer.execute('BEGIN IMMEDIATE')

            assert_equal ['delete', 2], modes_of(sqlite.connect(path))
          end
        end
      end

      it 'is on, and synced at every commit' do
        in_file { |path| assert_equal ['wal', 2], modes_of(sqlite.connect(path)) }
      end
    end

    it "compares a column with the decimal collation by value, in SQL's own comparisons" do
      connection.execute_batch(<<~SQL)
        CREATE TABLE prices (price TEXT COLLATE decimal UNIQUE CHECK (price < 1000));
        INSERT INTO prices VALUES ('10.5'), ('9.0'), ('-1.5'), ('100.0');
      SQL
      queries = ['SELECT price FROM prices ORDER BY price', 'SELECT max(price) FROM prices',
                 'SELECT price FROM prices WHERE price BETWEEN 9 AND 10.50 ORDER BY price']

      assert_equal(
        [%w[-1.5 9.0 10.5 100.0], %w[100.0], %w[9.0 10.5]],
        queries.map { |sql| connection.execute(sql).flatten }
      )
    end

    it 'sums decimals exactly with decimal_sum, each group from nothing' do
      connection.execute_batch(<<~SQL)
        CREATE TABLE prices (shop INTEGER, price TEXT COLLATE decimal);
        INSERT INTO prices VALUES (1, '0.1'), (1, '0.2'), (2, '12345678901234567890.12');
      SQL

      assert_equal [[1, '0.3'], [2, '12345678901234567890.12']],
                   connection.execute('SELECT shop, decimal_sum(price) FROM prices GROUP BY shop ORDER BY shop')
    end

    it "returns a connection that keeps the statements it's asked to prepare" do
      assert_instance_of Skyward::ORM::Adapters::SQLite::Connection, sqlite.connect(':memory:')
    end
  end

  describe '.pool_size' do
    it 'keeps the size asked for' do
      assert_equal 5, sqlite.pool_size('todos.db', 5)
    end

    it 'is one for :memory:, where each connection opens its own database' do
      assert_equal 1, sqlite.pool_size(':memory:', 5)
    end
  end

  describe '.require_version' do
    it 'accepts SQLite 3.35, the first with RETURNING' do
      assert_nil sqlite.require_version('3.35.0')
    end

    it 'refuses an older SQLite' do
      expected = 'Skyward ORM needs SQLite 3.35 or later, for RETURNING, but the sqlite3 gem loaded SQLite 3.34.1. ' \
                 "Update the sqlite3 gem, or the SQLite it's built against."

      assert_raises_with_message(Skyward::Core::BootError, expected) { sqlite.require_version('3.34.1') }
    end
  end

  describe '.placeholder' do
    it 'is a question mark at every position' do
      assert_equal '?', sqlite.placeholder(2)
    end
  end

  describe '.bind_limit' do
    it "is SQLITE_MAX_VARIABLE_NUMBER's default, as the sqlite3 gem can't read the limit SQLite was built with" do
      assert_equal 32_766, sqlite.bind_limit
    end
  end

  describe '.unlimited' do
    it 'is LIMIT -1, which SQLite needs before an OFFSET' do
      assert_equal [[3]], sqlite.connect(':memory:').execute("SELECT 3 #{sqlite.unlimited} OFFSET 0")
    end
  end

  describe '.sql_type' do
    it 'maps each column type to the type a migration writes' do
      declared = %i[
        integer float decimal string boolean date time enum string_enum integer_enum uuid bytes int32 int16 json
      ]
      types = declared.to_h do |type|
        [type, sqlite.sql_type(TestDatabase.column(type))]
      end

      assert_equal(
        { integer: 'INTEGER', float: 'REAL', decimal: 'TEXT COLLATE decimal', string: 'TEXT',
          boolean: 'INTEGER', date: 'TEXT', time: 'TEXT', enum: 'TEXT', string_enum: 'TEXT',
          integer_enum: 'INTEGER', uuid: 'TEXT', bytes: 'BLOB', int32: 'INTEGER', int16: 'INTEGER', json: 'TEXT' },
        types
      )
    end

    it 'writes an Array column as TEXT, whatever its element' do
      types = %i[integer float decimal string boolean date time enum string_enum integer_enum].map do |element|
        sqlite.sql_type(TestDatabase.column(:array, element:))
      end

      assert_equal ['TEXT'], types.uniq
    end

    it 'has none for an untyped column' do
      assert_nil sqlite.sql_type(TestDatabase.column(:untyped))
    end
  end

  describe '.identity' do
    it 'has no clause, since an INTEGER PRIMARY KEY numbers its rows' do
      assert_nil sqlite.identity
    end
  end

  describe '.alters_in_place?' do
    it "is false, since SQLite can't change a column or a constraint, so a migration rebuilds the table" do
      refute_predicate sqlite, :alters_in_place?
    end
  end

  describe '.default_expression' do
    it 'puts the expression in parentheses, which SQLite needs for anything but a literal' do
      connection = sqlite.connect(':memory:')
      connection.execute("CREATE TABLE stamps (at TEXT DEFAULT #{sqlite.default_expression("datetime('now')")})")
      connection.execute('INSERT INTO stamps DEFAULT VALUES')

      assert_match(/\A\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\z/, connection.execute('SELECT at FROM stamps').dig(0, 0))
    end
  end

  describe '.finite_decimal_default' do
    it 'quotes the digits, since SQLite would store an unquoted number through a REAL' do
      digits = '12345678901234567890.123456789'
      default = sqlite.finite_decimal_default(digits)
      connection.execute("CREATE TABLE prices (price TEXT COLLATE decimal DEFAULT #{default})")
      connection.execute('INSERT INTO prices DEFAULT VALUES')

      assert_equal [[digits]], connection.execute('SELECT price FROM prices')
    end
  end

  describe '.catalog_default' do
    it "is the default as it's written, which the catalog reads back the same" do
      written = ["(datetime('now'))", "'{}'"]

      assert_equal(written, written.map { |default| sqlite.catalog_default(default) })
    end
  end

  describe '.same_rule?' do
    it 'compares the rules as SQLite keeps them, as they were written' do
      written = 'CHECK (length(title) <= 5)'
      found = ['check(length(title)<=5)', 'CHECK (length(title) <= 6)'].map do |had|
        sqlite.same_rule?(connection, :todos, had, written)
      end

      assert_equal [true, false], found
    end
  end

  describe '.compatible?' do
    it 'accepts any declared type for an untyped column' do
      assert sqlite.compatible?(TestDatabase.column(:untyped), 'BLOB')
    end

    it 'refuses a decimal without the decimal collation, and the collation for any other type' do
      declared = [[:decimal, 'TEXT'], [:string, 'TEXT COLLATE decimal'], [:enum, 'TEXT COLLATE decimal']]

      assert(declared.none? { |type, sql_type| sqlite.compatible?(TestDatabase.column(type), sql_type) })
    end

    it 'accepts a declared type with the same affinity as the one a migration writes' do
      declared = [
        [:integer, 'INTEGER'],
        [:integer, 'bigint'],
        [:boolean, 'int'],
        [:float, 'DOUBLE PRECISION'],
        [:float, 'float'],
        [:decimal, 'varchar(40) COLLATE decimal'],
        [:string, 'varchar(255)'],
        [:enum, 'CLOB'],
        [:string_enum, 'CLOB'],
        [:integer_enum, 'smallint'],
        [:date, 'text'],
        [:boolean, 'BOOLEAN'],
        [:date, 'DATE'],
        [:time, 'DATETIME'],
        [:time, 'DATETIME(6)'],
        [:uuid, 'varchar(36)'],
        [:bytes, 'blob'],
        [:int32, 'int'],
        [:int16, 'smallint'],
        [:json, 'varchar']
      ]

      assert(declared.all? { |type, sql_type| sqlite.compatible?(TestDatabase.column(type), sql_type) })
    end

    it 'refuses a declared type with another affinity' do
      declared = [[:integer, 'TEXT'], [:string, 'BLOB'], [:string, ''], [:time, 'BLOB'], [:float, 'NUMERIC'],
                  [:uuid, 'BLOB'], [:bytes, 'TEXT'], [:int32, 'TEXT'], [:int16, 'REAL'], [:json, 'JSON'],
                  [:integer_enum, 'TEXT']]

      assert(declared.none? { |type, sql_type| sqlite.compatible?(TestDatabase.column(type), sql_type) })
    end
  end

  describe '.compatible? for an Array column' do
    it 'accepts a declared type with TEXT affinity' do
      assert(
        %w[TEXT varchar(255) CLOB].all? do |sql_type|
          sqlite.compatible?(TestDatabase.column(:array, element: :integer), sql_type)
        end
      )
    end

    it 'refuses any other affinity' do
      refute(
        %w[INTEGER REAL BLOB NUMERIC].any? do |sql_type|
          sqlite.compatible?(TestDatabase.column(:array, element: :date), sql_type)
        end
      )
    end
  end

  describe '.compatible? with NUMERIC affinity' do
    it 'refuses every type but bool, date and time, since NUMERIC affinity turns text such as "1.10" into a number' do
      numeric = %w[NUMERIC DECIMAL(10,2) BOOLEAN DATETIME]
      refused = %i[integer float decimal string enum].product(numeric)

      assert(refused.none? { |type, sql_type| sqlite.compatible?(TestDatabase.column(type), sql_type) })
    end

    it 'reads back == what was written to BOOLEAN, DATE and DATETIME(6) columns' do
      connection.execute_batch('CREATE TABLE events (done BOOLEAN, on_date DATE, at DATETIME(6))')
      written = [true, Date.new(2026, 11, 11), Time.utc(2026, 11, 11, 9, 30, 0, 123_456)]
      connection.execute('INSERT INTO events VALUES (?, ?, ?)', written.map { |value| sqlite.encode(value) })
      row = connection.execute('SELECT done, on_date, at FROM events').fetch(0)

      assert_equal(
        written,
        %i[boolean date time].zip(row).map do |type, value|
          sqlite.decode(TestDatabase.column(type), value)
        end
      )
    end
  end

  describe '.column_type' do
    it 'has none for a column declared with no type' do
      assert_nil sqlite.column_type('')
    end

    it 'reads TEXT with the decimal collation as BigDecimal' do
      assert_equal :decimal, sqlite.column_type('TEXT COLLATE decimal')
    end

    it 'reads INTEGER, REAL and TEXT affinity as Integer, Float and String' do
      read = %w[INTEGER bigint REAL float TEXT varchar(255)]

      assert_equal(%i[integer integer float float string string], read.map { |sql_type| sqlite.column_type(sql_type) })
    end

    it 'reads BOOLEAN, DATE and DATETIME, the names Rails writes, with any precision, as bool, Date and Time' do
      read = %w[BOOLEAN date DATETIME DATETIME(6)]

      assert_equal(%i[boolean date time time], read.map { |sql_type| sqlite.column_type(sql_type) })
    end

    it 'returns only a type compatible? accepts for the same SQL type' do
      read = ['INTEGER', 'REAL', 'TEXT', 'TEXT COLLATE decimal', 'BLOB', 'BOOLEAN', 'DATE', 'DATETIME(6)']

      assert(read.all? { |sql_type| sqlite.compatible?(TestDatabase.column(sqlite.column_type(sql_type)), sql_type) })
    end

    it 'has none for any other NUMERIC affinity' do
      read = ['NUMERIC', 'DECIMAL(10,2)']

      assert_equal([nil] * 2, read.map { |sql_type| sqlite.column_type(sql_type) })
    end
  end

  describe '.encode' do
    it 'stores true as 1' do
      assert_equal 1, sqlite.encode(true)
    end

    it 'stores false as 0' do
      assert_equal 0, sqlite.encode(false)
    end

    it 'stores a symbol as its name' do
      assert_equal 'high', sqlite.encode(:high)
    end

    it "stores a time as fixed-width UTC text, CURRENT_TIMESTAMP's format with a fraction, " \
       'so text order is time order' do
      assert_equal '2026-10-18 09:30:00.000000', sqlite.encode(Time.new(2026, 10, 18, 19, 30, 0, '+10:00'))
    end

    it 'keeps a time to the microsecond, as PostgreSQL does' do
      assert_equal '2026-10-18 09:30:00.123456',
                   sqlite.encode(Time.utc(2026, 10, 18, 9, 30, 123_456_789/1_000_000_000r))
    end

    it 'stores a date as ISO 8601' do
      assert_equal '2026-10-18', sqlite.encode(Date.new(2026, 10, 18))
    end

    it 'refuses a BigDecimal of more than 1,000 digits on either side of its point, before writing them out' do
      { '1e1000' => 1001, '1e-1001' => 1001, '1e999999999' => 1_000_000_000 }.each do |text, digits|
        message = "SQLite takes a BigDecimal of at most 1000 digits, not #{digits}"
        assert_raises_with_message(ArgumentError, message) { sqlite.encode(BigDecimal(text)) }
      end
    end

    it 'stores a BigDecimal of 1,000 digits, and Infinity' do
      assert_equal ['9' * 1000, 'Infinity'],
                   [sqlite.encode(BigDecimal('9' * 1000)).delete_suffix('.0'), sqlite.encode(BigDecimal('Infinity'))]
    end

    it 'stores a BigDecimal as its digits, without an exponent' do
      assert_equal(
        %w[1.5 2.0 -0.0000001 12345678901234567890.123456789],
        %w[1.5 2 -1e-7 12345678901234567890.123456789].map { |text| sqlite.encode(BigDecimal(text)) }
      )
    end

    it 'passes anything else through' do
      assert_equal 'Milk', sqlite.encode('Milk')
    end
  end

  describe '.encode_bytes' do
    it "is the String's bytes as binary, whatever its encoding" do
      encoded = ['é', 'é'.encode(Encoding::UTF_16LE), "\xFF\x00".b].map { |bytes| sqlite.encode_bytes(bytes) }

      assert_equal(["\xC3\xA9".b, "\xE9\x00".b, "\xFF\x00".b], encoded)
    end
  end

  describe '.bytes_literal' do
    it 'is a BLOB literal, which the catalog reads back the same' do
      literals = ['', "it's", "\xFF\x00"].map { |bytes| sqlite.bytes_literal(bytes) }
      columns = literals.map.with_index { |literal, index| "c#{index} BLOB DEFAULT #{literal}" }
      connection.execute("CREATE TABLE files (#{columns.join(', ')})")

      assert_equal [%w[x'' x'69742773' x'ff00'], literals],
                   [literals, sqlite.tables(connection).fetch(0).columns.map(&:default)]
    end
  end

  describe '.conversion' do
    it 'casts text to a BLOB and back' do
      assert_equal ['CAST(a AS BLOB)', 'CAST(a AS varchar(9))'],
                   [sqlite.conversion('a', 'TEXT', 'BLOB'), sqlite.conversion('a', 'BLOB', 'varchar(9)')]
    end

    it 'leaves any other type to the affinity of the column it goes in' do
      pairs = [%w[TEXT INTEGER], %w[INTEGER BLOB], %w[BLOB blob], ['', 'TEXT'], ['TEXT', '']]

      assert_equal(['a'], pairs.map { |from, to| sqlite.conversion('a', from, to) }.uniq)
    end
  end

  describe '.encode_array' do
    it 'stores an empty array as []' do
      assert_equal '[]', sqlite.encode_array([])
    end

    it "stores a JSON array of each item as the adapter stores it, but a boolean as JSON's" do
      items = [1, 1.5, true, false, 'say "hi"', :high, Date.new(2026, 10, 18), Time.utc(2026, 10, 18, 9, 30),
               BigDecimal('1.5')]

      assert_equal '[1,1.5,true,false,"say \\"hi\\"","high","2026-10-18","2026-10-18 09:30:00.000000","1.5"]',
                   sqlite.encode_array(items)
    end
  end

  describe '.decoding' do
    define_method(:decoder) do |column|
      source = "->(row) { #{sqlite.decoding(column, 'row[0]')} }"
      Object.new.instance_eval(source, __FILE__, __LINE__)
    end

    it 'decodes the value any expression names, as decode does, for every column type' do
      unions = { enum: %i[high mon fri], integer_enum: [12, 24] }
      stored = {
        integer: 42, integer_enum: 12, int32: 7, int16: -3, float: 1.5,
        decimal: '12345678901234567890.123456789', string: 'Milk',
        uuid: '0b9d5f2e-7c4a-4e1b-9f3d-2a6c8e0b1d4f', bytes: "\xFF\x00".b, boolean: 1, date: '2026-10-18',
        time: '2026-10-18 09:30:00.123456', enum: 'high', json: '{"list":[1]}', untyped: 'anything'
      }.map { |type, value| [TestDatabase.column(type, union: unions.fetch(type, [])), value] }
      items = {
        integer: '[1,2]', float: '[2,1.5]', decimal: '["1.5"]', string: '["a",""]', boolean: '[true,false]',
        date: '["2026-10-18"]', time: '["2026-10-18 09:30:00.000000"]', enum: '["mon",null]'
      }.map { |element, value| [TestDatabase.column(:array, element:, union: unions.fetch(element, [])), value] }
      values = stored + items

      assert_equal(
        values.map { |column, value| sqlite.decode(column, value) },
        values.map { |column, value| decoder(column).call([value]) }
      )
    end

    it "refuses JSON that isn't an array for an Array column, naming it" do
      decode = decoder(TestDatabase.column(:array, element: :integer))
      assert_raises_with_message(TypeError, '{"a":1} isn\'t a JSON array') { decode.call(['{"a":1}']) }
    end
  end

  describe '.decode' do
    it 'reads 1 as true' do
      assert sqlite.decode(TestDatabase.column(:boolean), 1)
    end

    it 'reads 0 as false' do
      refute sqlite.decode(TestDatabase.column(:boolean), 0)
    end

    it 'reads a date' do
      assert_equal Date.new(2026, 10, 18), sqlite.decode(TestDatabase.column(:date), '2026-10-18')
    end

    it 'reads a time back == to the one written, to the microsecond' do
      time = Time.new(2026, 10, 18, 19, 30, 123_456_789/1_000_000_000r, '+10:00')

      assert_equal time.floor(6), sqlite.decode(TestDatabase.column(:time), sqlite.encode(time))
    end

    it 'reads a time in UTC' do
      assert_predicate sqlite.decode(TestDatabase.column(:time), '2026-10-18 09:30:00.000000'), :utc?
    end

    it "reads CURRENT_TIMESTAMP's format, which has no fraction" do
      assert_equal Time.utc(2026, 10, 18, 9, 30), sqlite.decode(TestDatabase.column(:time), '2026-10-18 09:30:00')
    end

    it "refuses a value an enum of each kind doesn't list" do
      [[:enum, %i[low], 'high'], [:string_enum, %w[low], 'high'],
       [:integer_enum, [12], 13]].each do |type, union, value|
        assert_raises(TypeError) { sqlite.decode(TestDatabase.column(type, union:), value) }
      end
    end

    it 'reads the Symbol, String or Integer an enum lists' do
      read = [[:enum, %i[low high], 'high'], [:string_enum, %w[low high], 'high'], [:integer_enum, [12, 24], 24]]
             .map { |type, union, value| sqlite.decode(TestDatabase.column(type, union:), value) }

      assert_equal [:high, 'high', 24], read
    end

    it "reads a decimal's text as a BigDecimal, with every digit" do
      assert_equal BigDecimal('12345678901234567890.123456789'),
                   sqlite.decode(TestDatabase.column(:decimal), '12345678901234567890.123456789')
    end

    it 'reads JSON into a Hash, frozen at every level' do
      read = sqlite.decode(TestDatabase.column(:json), +'{"list":[{"deep":"ü"}]}')

      assert_equal [{ 'list' => [{ 'deep' => 'ü' }] }, true],
                   [read, [read, read['list'], read['list'][0], read['list'][0]['deep']].all?(&:frozen?)]
    end

    it 'passes an integer through' do
      assert_equal 42, sqlite.decode(TestDatabase.column(:integer), 42)
    end

    it 'passes a float through' do
      assert_in_delta 1.5, sqlite.decode(TestDatabase.column(:float), 1.5)
    end

    it 'freezes a string' do
      assert_predicate sqlite.decode(TestDatabase.column(:string), +'Milk'), :frozen?
    end

    it 'reads text other SQL left in a BLOB column as its bytes' do
      assert_equal "\xC3\xA9".b, sqlite.decode(TestDatabase.column(:bytes), 'é')
    end

    it 'passes an untyped value through, frozen' do
      assert_predicate sqlite.decode(TestDatabase.column(:untyped), +'Milk'), :frozen?
    end

    it "reads back what was written to a decimal's TEXT column, with every digit" do
      connection.execute("CREATE TABLE prices (price #{sqlite.sql_type(TestDatabase.column(:decimal))})")
      written = BigDecimal('12345678901234567890.123456789')
      connection.execute('INSERT INTO prices VALUES (?)', [sqlite.encode(written)])

      assert_equal written,
                   sqlite.decode(
                     TestDatabase.column(:decimal),
                     connection.execute('SELECT price FROM prices').dig(0, 0)
                   )
    end

    it 'reads back what was written to a uuid, an int32 and an int16 column, as a frozen String and Integers' do
      id, logins, rank = %i[uuid int32 int16].map { |type| sqlite.sql_type(TestDatabase.column(type)) }
      connection.execute("CREATE TABLE refined (id #{id}, logins #{logins}, rank #{rank})")
      written = ['0b9d5f2e-7c4a-4e1b-9f3d-2a6c8e0b1d4f', 2_147_483_647, -32_768]
      connection.execute('INSERT INTO refined VALUES (?, ?, ?)', written.map { |value| sqlite.encode(value) })
      read = connection.execute('SELECT * FROM refined').fetch(0).zip(%i[uuid int32 int16]).map do |value, type|
        sqlite.decode(TestDatabase.column(type), value)
      end

      assert_equal [written, true], [read, read.fetch(0).frozen?]
    end
  end

  describe '.decode of a bytes column' do
    it 'reads back every byte written, as a frozen binary String' do
      connection.execute("CREATE TABLE files (content #{sqlite.sql_type(TestDatabase.column(:bytes))})")
      written = Array.new(256, &:itself).pack('C*')
      connection.execute('INSERT INTO files VALUES (?)', [sqlite.encode_bytes(written)])
      stored, type = connection.execute('SELECT content, typeof(content) FROM files').fetch(0)
      read = sqlite.decode(TestDatabase.column(:bytes), stored)

      assert_equal ['blob', written, Encoding::BINARY, true], [type, read, read.encoding, read.frozen?]
    end
  end

  describe '.decode of an Array column' do
    it "reads each item by the element's type, freezing the Array and each item" do
      read = sqlite.decode(TestDatabase.column(:array, element: :string), '["a","b"]')

      assert_equal [%w[a b], true, [true, true]], [read, read.frozen?, read.map(&:frozen?)]
    end

    it "refuses JSON that isn't an array" do
      assert_raises(TypeError) { sqlite.decode(TestDatabase.column(:array, element: :integer), '5') }
    end

    it 'reads an Integer in an Array of Float as a Float' do
      read = sqlite.decode(TestDatabase.column(:array, element: :float), '[2,1.5]')

      assert_equal [[2.0, 1.5], [Float, Float]], [read, read.map(&:class)]
    end

    it "refuses an item an enum of each kind doesn't list" do
      lists = [[:enum, %i[mon], '["sat"]'], [:string_enum, %w[mon], '["sat"]'], [:integer_enum, [12], '[13]']]

      lists.each do |element, union, stored|
        assert_raises(TypeError) { sqlite.decode(TestDatabase.column(:array, element:, union:), stored) }
      end
    end

    it 'reads a null item of an Array of each kind of enum as nil' do
      lists = [[:enum, [:mon]], [:string_enum, ['mon']], [:integer_enum, [12]]].map do |element, union|
        sqlite.decode(TestDatabase.column(:array, element:, union:), JSON.generate([*union, nil]))
      end

      assert_equal [[:mon, nil], ['mon', nil], [12, nil]], lists
    end

    it 'reads back what was written to an array of each element type' do
      written = {
        integer: [1, -2**62],
        float: [1.5, -2.5e-8, 1e20],
        decimal: [BigDecimal('12345678901234567890.123456789'), BigDecimal('-0.5')],
        string: ['a,b', 'say "hi"', '{x}', 'back\\slash', 'NULL', '', 'ü'],
        boolean: [true, false],
        date: [Date.new(2028, 2, 29)],
        time: [Time.utc(2026, 10, 18, 9, 30, 123_456/1_000_000r)],
        enum: %i[mon fri],
        string_enum: %w[mon fri],
        integer_enum: [12, -1]
      }
      columns = written.keys.map { |element| "#{element} #{sqlite.sql_type(TestDatabase.column(:array, element:))}" }
      connection.execute("CREATE TABLE arrays (#{columns.join(', ')})")
      connection.execute(
        "INSERT INTO arrays VALUES (#{Array.new(written.size, '?').join(', ')})",
        written.values.map { |items| sqlite.encode_array(items) }
      )
      read = connection.execute('SELECT * FROM arrays').fetch(0).zip(written.keys).to_h do |value, element|
        [element, sqlite.decode(TestDatabase.column(:array, element:, union: written.fetch(element)), value)]
      end

      assert_equal written, read
    end
  end

  describe '.tables' do
    def table(name) = tables.find { |table| table.name == name }

    it 'asks its connection to keep none of the statements it reads the schema with' do
      prepared = []
      sqlite.tables(TestDatabase::Preparing.new(connection:, prepared:))

      assert_equal [false], prepared.map(&:last).uniq
    end

    it "reads each column's declared type, nullability and default, with a primary key never null" do
      expected = [
        catalog::Column.new(name: :id, type: 'INTEGER', nullable: false, default: nil, generated: nil),
        catalog::Column.new(name: :list_id, type: 'INTEGER', nullable: false, default: nil, generated: nil),
        catalog::Column.new(name: :title, type: 'varchar(200)', nullable: false, default: nil, generated: nil),
        catalog::Column.new(name: :done, type: 'INTEGER', nullable: false, default: '0', generated: nil),
        catalog::Column.new(name: :code, type: 'TEXT', nullable: true, default: nil, generated: nil)
      ]

      assert_equal expected, table(:todos).columns
    end

    it 'reads the decimal collation as part of a TEXT type, in any case, and no other collation' do
      connection.execute(<<~SQL)
        CREATE TABLE prices (
          price TEXT NOT NULL COLLATE Decimal, name TEXT COLLATE NOCASE, amount INTEGER COLLATE decimal
        )
      SQL

      assert_equal ['TEXT COLLATE decimal', 'TEXT', 'INTEGER'], table(:prices).columns.map(&:type)
    end

    it "reads a primary key that isn't an INTEGER PRIMARY KEY as never null" do
      connection = sqlite.connect(':memory:')
      connection.execute('CREATE TABLE tags (name TEXT PRIMARY KEY)')

      refute sqlite.tables(connection).fetch(0).columns.fetch(0).nullable
    end

    it 'reads a generated column, stored or virtual, with its expression and no default' do
      connection.execute(<<~SQL)
        CREATE TABLE searches (
          title TEXT NOT NULL,
          search TEXT NOT NULL GENERATED ALWAYS AS (lower(title)) STORED,
          length INTEGER AS (length(title)) VIRTUAL
        )
      SQL
      expected = [
        catalog::Column.new(name: :search, type: 'TEXT', nullable: false, default: nil, generated: 'lower(title)'),
        catalog::Column.new(name: :length, type: 'INTEGER', nullable: true, default: nil, generated: 'length(title)')
      ]

      assert_equal expected, table(:searches).columns.drop(1)
    end

    it "leaves out a virtual table's hidden columns" do
      connection.execute('CREATE VIRTUAL TABLE notes USING fts5(body)')

      assert_equal [:body], table(:notes).columns.map(&:name)
    end

    it 'reads a default as a migration writes it, putting back the parentheses SQLite drops from an expression' do
      connection = sqlite.connect(':memory:')
      connection.execute(<<~SQL)
        CREATE TABLE defaults (
          a TEXT DEFAULT 'it''s', b INTEGER DEFAULT -1, c REAL DEFAULT 1.5e3, d BLOB DEFAULT x'00',
          e TEXT DEFAULT NULL, f INTEGER DEFAULT true, g TEXT DEFAULT CURRENT_TIMESTAMP,
          h TEXT DEFAULT (lower('A')), i INTEGER DEFAULT 0x1F
        )
      SQL
      defaults = sqlite.tables(connection).fetch(0).columns.map(&:default)

      assert_equal ["'it''s'", '-1', '1.5e3', "x'00'", 'NULL', 'true', '(CURRENT_TIMESTAMP)', "(lower('A'))", '0x1F'],
                   defaults
    end

    it 'reads each index, with its statement, but not those its constraints make' do
      expected = [
        catalog::Index.new(
          name: 'todos_code_index',
          columns: [:code],
          unique: true,
          definition: 'CREATE UNIQUE INDEX todos_code_index ON todos (code)'
        ),
        catalog::Index.new(
          name: 'todos_list_id_done_index',
          columns: %i[list_id done],
          unique: false,
          definition: 'CREATE INDEX todos_list_id_done_index ON todos (list_id, done)'
        )
      ]

      assert_equal expected, table(:todos).indexes
    end

    it 'reads an index on an expression as having no columns' do
      expected = catalog::Index.new(
        name: 'lists_slug_index',
        columns: [],
        unique: true,
        definition: 'CREATE UNIQUE INDEX lists_slug_index ON lists (lower(slug))'
      )

      assert_equal [expected], table(:lists).indexes
    end

    it 'reads each constraint from the CREATE TABLE' do
      expected = [
        catalog::Constraint.new(
          name: nil,
          kind: :primary_key,
          columns: [:id],
          references: nil,
          definition: 'PRIMARY KEY ("id")'
        ),
        catalog::Constraint.new(
          name: 'todos_list_id_fkey',
          kind: :foreign_key,
          columns: [:list_id],
          references: :lists,
          definition: 'FOREIGN KEY ("list_id") REFERENCES lists ON DELETE RESTRICT'
        ),
        catalog::Constraint.new(
          name: 'todos_title_check',
          kind: :check,
          columns: [:title],
          references: nil,
          definition: 'CHECK (length(title) > 0)'
        ),
        catalog::Constraint.new(
          name: nil,
          kind: :check,
          columns: [:done],
          references: nil,
          definition: 'CHECK (done IN (0, 1))'
        )
      ]

      assert_equal expected, table(:todos).constraints
    end

    it "leaves out SQLite's own tables, and reads a table with no indexes" do
      connection = sqlite.connect(':memory:')
      connection.execute('CREATE TABLE counters (id INTEGER PRIMARY KEY AUTOINCREMENT)')

      assert_equal([[:counters, []]], sqlite.tables(connection).map { |table| [table.name, table.indexes] })
    end
  end

  describe '.begin_transaction' do
    it "takes SQLite's write lock, so a transaction that reads before it writes can't find another wrote between" do
      in_file do |path|
        sqlite.connect(path).execute(sqlite.begin_transaction)

        assert_raises(SQLite3::BusyException) { SQLite3::Database.new(path).execute('BEGIN IMMEDIATE') }
      end
    end
  end

  describe '.begin_migration' do
    it "turns foreign keys off, then takes SQLite's write lock as the transaction begins, so a second migrator waits" do
      assert_equal 'PRAGMA foreign_keys = OFF; BEGIN IMMEDIATE', sqlite.begin_migration
    end

    it 'keeps the rows that refer to a table rebuilt in its transaction, which would cascade with foreign keys on' do
      cascading = sqlite.connect(':memory:')
      cascading.execute_batch(<<~SQL)
        CREATE TABLE lists (id INTEGER PRIMARY KEY);
        CREATE TABLE todos (id INTEGER PRIMARY KEY, list_id INTEGER NOT NULL REFERENCES lists ON DELETE CASCADE);
        INSERT INTO lists (id) VALUES (1);
        INSERT INTO todos (list_id) VALUES (1);
      SQL
      cascading.execute_batch(sqlite.begin_migration)
      cascading.execute_batch(<<~SQL)
        CREATE TABLE new_lists (id INTEGER PRIMARY KEY, name TEXT);
        INSERT INTO new_lists (id) SELECT id FROM lists;
        DROP TABLE lists;
        ALTER TABLE new_lists RENAME TO lists;
        COMMIT;
      SQL

      assert_equal [[1, 1]], cascading.execute('SELECT id, list_id FROM todos')
    end
  end

  describe '.foreign_key_violations' do
    it 'has none when every reference is there' do
      assert_empty sqlite.foreign_key_violations(connection)
    end

    it 'describes each row that refers to a missing one' do
      connection.execute('PRAGMA foreign_keys = OFF')
      connection.execute("INSERT INTO todos (list_id, title) VALUES (9, 'Eggs')")

      assert_equal ['todos row 2 refers to a missing lists row (foreign key 0)'],
                   sqlite.foreign_key_violations(connection)
    end
  end

  describe '.end_migration' do
    it 'turns foreign keys back on' do
      assert_equal 'PRAGMA foreign_keys = ON', sqlite.end_migration
    end
  end

  describe '.violation' do
    it "is nil for an error that isn't a constraint" do
      assert_nil violation('SELECT * FROM missing', :missing)
    end

    it "names a unique index on an expression, which SQLite's message names by its index, with no columns" do
      assert_equal violation_of(:unique, 'lists_slug_index', [], "UNIQUE constraint failed: index 'lists_slug_index'"),
                   violation("INSERT INTO lists (name, slug) VALUES ('Work', 'HOME')", :lists)
    end

    it 'names a unique constraint, from its columns' do
      assert_equal violation_of(:unique, 'lists_name_key', [:name], 'UNIQUE constraint failed: lists.name'),
                   violation("INSERT INTO lists (name) VALUES ('Home')", :lists)
    end

    it 'reads a duplicate primary key as unique' do
      assert_equal violation_of(:unique, nil, [:id], 'UNIQUE constraint failed: lists.id'),
                   violation("INSERT INTO lists (id, name) VALUES (1, 'Work')", :lists)
    end

    it 'names a unique index, from its columns' do
      assert_equal violation_of(:unique, 'todos_code_index', [:code], 'UNIQUE constraint failed: todos.code'),
                   violation("INSERT INTO todos (list_id, title, code) VALUES (1, 'Eggs', 'milk')", :todos)
    end

    it "leaves out what the schema it was given doesn't have" do
      assert_equal [
        violation_of(:unique, nil, [:name], 'UNIQUE constraint failed: lists.name'),
        violation_of(:unique, 'lists_slug_index', [], "UNIQUE constraint failed: index 'lists_slug_index'")
      ],
                   [
                     violation("INSERT INTO lists (name) VALUES ('Home')", :lists, []),
                     violation("INSERT INTO lists (name, slug) VALUES ('Work', 'HOME')", :lists, [])
                   ]
    end

    it "reads a not-null violation's column" do
      assert_equal violation_of(:not_null, nil, [:name], 'NOT NULL constraint failed: lists.name'),
                   violation('INSERT INTO lists (name) VALUES (NULL)', :lists)
    end

    it "reads a check's columns from the schema" do
      assert_equal violation_of(:check, 'todos_title_check', [:title], 'CHECK constraint failed: todos_title_check'),
                   violation("INSERT INTO todos (list_id, title) VALUES (1, '')", :todos)
    end

    it "reads a check's columns from any table when it isn't told which was written" do
      assert_equal violation_of(:check, 'todos_title_check', [:title], 'CHECK constraint failed: todos_title_check'),
                   violation("INSERT INTO todos (list_id, title) VALUES (1, '')", nil)
    end

    it 'has no columns for a check with no name, which SQLite reports by its expression' do
      assert_equal violation_of(:check, 'done IN (0, 1)', [], 'CHECK constraint failed: done IN (0, 1)'),
                   violation("INSERT INTO todos (list_id, title, done) VALUES (1, 'Eggs', 2)", :todos)
    end

    it "reads the one foreign key of the table written, since SQLite's message names none" do
      assert_equal violation_of(:foreign_key, 'todos_list_id_fkey', [:list_id], 'FOREIGN KEY constraint failed'),
                   violation("INSERT INTO todos (list_id, title) VALUES (9, 'Eggs')", :todos)
    end

    it 'reads a RESTRICT foreign key that refers to the table written' do
      assert_equal violation_of(:foreign_key, 'todos_list_id_fkey', [:list_id], 'FOREIGN KEY constraint failed'),
                   violation('DELETE FROM lists', :lists)
    end

    it "can't say which foreign key failed when more than one could have" do
      connection.execute('CREATE TABLE shares (list_id INTEGER REFERENCES lists, todo_id INTEGER REFERENCES todos)')

      assert_equal violation_of(:foreign_key, nil, [], 'FOREIGN KEY constraint failed'),
                   violation('INSERT INTO shares (list_id, todo_id) VALUES (9, 1)', :shares)
    end

    it "reads the one foreign key any table has when it isn't told which was written" do
      assert_equal violation_of(:foreign_key, 'todos_list_id_fkey', [:list_id], 'FOREIGN KEY constraint failed'),
                   violation("INSERT INTO todos (list_id, title) VALUES (9, 'Eggs')", nil)
    end

    it "can't say which foreign key failed when it isn't told which table was written and the tables have more" do
      connection.execute('CREATE TABLE shares (list_id INTEGER REFERENCES lists)')

      assert_equal violation_of(:foreign_key, nil, [], 'FOREIGN KEY constraint failed'),
                   violation("INSERT INTO todos (list_id, title) VALUES (9, 'Eggs')", nil)
    end

    it "is nil for a constraint it doesn't report, such as a trigger's" do
      connection.execute("CREATE TRIGGER no_lists BEFORE INSERT ON lists BEGIN SELECT RAISE(ABORT, 'no'); END")

      assert_nil violation("INSERT INTO lists (name) VALUES ('Work')", :lists)
    end
  end
end
