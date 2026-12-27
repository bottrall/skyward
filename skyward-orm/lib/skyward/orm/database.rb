# frozen_string_literal: true

class Skyward::ORM::Database
  Held = Data.define(
    :connection, #: Skyward::ORM::_Connection
    :fiber, #: Fiber
    :transaction, #: bool
    :depth #: Integer
  )

  Statements = Data.define(
    :start, #: String
    :commit, #: Array[String]
    :rollback #: Array[String]
  )

  TRANSACTION = Statements.new(start: 'BEGIN', commit: ['COMMIT'], rollback: ['ROLLBACK']) #: Statements

  FOREIGN = 'this transaction belongs to another fiber; start your own, or return the result to the block' #: String

  SHAPES = 1_000 #: Integer

  # @rbs @adapter: Skyward::ORM::_Adapter
  # @rbs @pool: Skyward::ORM::Connection::Pool
  # @rbs @column_types: Skyward::ORM::Tables::ColumnTypes
  # @rbs @tables: Array[Skyward::ORM::Catalog::Table]?
  # @rbs @check: bool
  # @rbs @checked: Set[singleton(Skyward::ORM::Record)]
  # @rbs @lock: Thread::Mutex
  # @rbs @decoders: Hash[[singleton(Skyward::ORM::Record), Class, Array[Symbol]], ^(Array[untyped]) -> untyped]
  # @rbs @sql: Hash[untyped, String]
  # @rbs @query_decoders: Hash[[Class, Array[Symbol]], ^(Array[untyped]) -> untyped]
  # @rbs @held_key: Symbol
  # @rbs @prepared_statements: bool

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs pool: Skyward::ORM::Connection::Pool
  # @rbs column_types: Skyward::ORM::Tables::ColumnTypes
  # @rbs tables: Array[Skyward::ORM::Catalog::Table]?
  # @rbs check: bool
  # @rbs prepared_statements: bool
  # @rbs return: void
  def initialize(adapter, pool, column_types, tables, check:, prepared_statements: true)
    @adapter = adapter
    @pool = pool
    @column_types = column_types
    @tables = tables
    @check = check
    @prepared_statements = prepared_statements
    @checked = Set.new.freeze
    @lock = Thread::Mutex.new
    @decoders = {}
    @sql = {}
    @sql.freeze
    @query_decoders = {}
    @held_key = :"skyward_orm_transaction_#{object_id}"
  end

  # @rbs [T] () { (Skyward::ORM::_Connection connection) -> T } -> T
  def connection(&)
    held = Fiber[@held_key] #: Held?
    return pool_with_schema_read.with(&) unless held
    raise FiberError, FOREIGN unless owned?(held)

    yield held.connection
  end

  # @rbs [T] () { () -> T } -> T
  def transaction(&block)
    held = Fiber[@held_key] #: Held?
    return atomically(held.connection, held.depth + 1, &block) if held && owned?(held)

    pool_with_schema_read.with { |connection| atomically(connection, 0, &block) }
  end

  # @rbs return: bool
  def transaction?
    held = Fiber[@held_key] #: Held?
    !held.nil? && held.transaction && owned?(held)
  end

  # @rbs return: void
  def hold
    connection = pool_with_schema_read.checkout
    Fiber[@held_key] = Held.new(connection:, fiber: Fiber.current, transaction: false, depth: 0)
    connection.execute(TRANSACTION.start)
  end

  # @rbs return: void
  def release
    held = Fiber[@held_key] #: Held?
    return unless held

    Fiber[@held_key] = nil
    begin
      TRANSACTION.rollback.each { |sql| held.connection.execute(sql) }
    ensure
      @pool.checkin(held.connection)
    end
  end

  # @dynamic adapter
  attr_reader :adapter #: Skyward::ORM::_Adapter

  # @dynamic column_types
  attr_reader :column_types #: Skyward::ORM::Tables::ColumnTypes

  # @rbs return: Array[Skyward::ORM::Catalog::Table]
  def tables = @tables ||= @pool.with { |connection| @adapter.tables(connection) }

  # @rbs table: Symbol
  # @rbs had: String
  # @rbs wanted: String
  # @rbs return: bool
  def same_rule?(table, had, wanted)
    connection { |checked_out| @adapter.same_rule?(checked_out, table, had, wanted) }
  end

  # @rbs sql: String
  # @rbs binds: Array[untyped]
  # @rbs return: Array[Array[untyped]]
  def execute(sql, binds = [])
    connection { |checked_out| checked_out.execute(sql, binds, prepare: @prepared_statements) }
  end

  # @rbs tables: Array[singleton(Skyward::ORM::Record)]
  # @rbs return: void
  def check(tables)
    @lock.synchronize do
      unchecked = tables.reject { |table| @checked.include?(table) }
      unchecked.each { |table| Skyward::ORM::Tables::Validation.validate(table) }
      mismatches = unchecked.filter_map do |table|
        SchemaCheck.mismatch(table, @column_types.columns(table), self.tables, @adapter)
      end
      raise Skyward::ORM::SchemaMismatch, mismatches.join("\n\n") unless mismatches.empty?

      @checked = (@checked | unchecked).freeze
    end
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs row: Class
  # @rbs expressed: Array[Symbol]
  # @rbs return: ^(Array[untyped]) -> untyped
  def decoder(table, row, expressed) = @decoders[[table, row, expressed]] ||= build(table, row, expressed)

  # @rbs key: untyped
  # @rbs &: () -> String
  # @rbs return: String
  def cached_sql(key)
    @sql.fetch(key) do
      rendered = yield.freeze
      @lock.synchronize { @sql[key] || cache_sql(key, rendered) }
    end
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs return: void
  def prepare(table)
    check([table]) if @check && !@checked.include?(table)
  end

  # @rbs error: StandardError
  # @rbs table: Symbol?
  # @rbs return: Skyward::ORM::Violation?
  def violation(error, table)
    tables = @tables
    @adapter.violation(error, tables, table) if tables
  end

  # @rbs row: Skyward::ORM::_Row[untyped] | String
  # @rbs *arguments: untyped
  # @rbs return: Array[untyped]
  def query(row, *arguments)
    case row
    when String then hashes(row, arguments)
    when Class then rows(row, arguments.fetch(0), arguments.drop(1))
    else raise ArgumentError, 'Skyward.query takes a row class or the SQL as its first argument'
    end
  end

  # @rbs sql: String
  # @rbs values: Array[untyped]
  # @rbs return: Array[Hash[Symbol, untyped]]
  def hashes(sql, values)
    columns, rows = run(sql, values)
    rows.map { |row| columns.zip(row).to_h }
  end

  # @rbs row: Class
  # @rbs sql: String
  # @rbs values: Array[untyped]
  # @rbs return: Array[untyped]
  def rows(row, sql, values)
    columns, fetched = run(sql, values)
    decode = @query_decoders[[row, columns]] ||= query_decoder(row, columns)
    fetched.map(&decode)
  end

  # @rbs migrations: Array[Skyward::ORM::Migrations::Runner::Migration]
  # @rbs return: Skyward::ORM::Migrations::Runner::outcome
  def migrate(migrations)
    changing_schema { |checked_out| Skyward::ORM::Migrations::Runner.run(@adapter, checked_out, migrations) }
  end

  # @rbs migrations: Array[Skyward::ORM::Migrations::Runner::Migration]
  # @rbs return: Skyward::ORM::Migrations::Runner::rolled_back
  def rollback(migrations)
    changing_schema { |checked_out| Skyward::ORM::Migrations::Runner.rollback(@adapter, checked_out, migrations) }
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs sql: String
  # @rbs binds: Array[untyped]
  # @rbs return: Integer | Skyward::ORM::Violation
  def write(table, sql, binds)
    prepare(table)
    connection do |checked_out|
      checked_out.execute(sql, binds, prepare: @prepared_statements)
      checked_out.changes
    end
  rescue StandardError => e
    violation(e, table.table_name) || raise
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs row: Class
  # @rbs sql: String
  # @rbs binds: Array[untyped]
  # @rbs return: Array[untyped] | Skyward::ORM::Violation
  def write_returning(table, row, sql, binds)
    prepare(table)
    decode = decoder(table, row, [])
    execute(sql, binds).map(&decode)
  rescue StandardError => e
    violation(e, table.table_name) || raise
  end

  private

  # @rbs return: Skyward::ORM::Connection::Pool
  def pool_with_schema_read
    tables
    @pool
  end

  # @rbs [T] () { (Skyward::ORM::_Connection connection) -> T } -> T
  def changing_schema
    connection do |checked_out|
      changed = yield checked_out
      tables = @adapter.tables(checked_out)
      @lock.synchronize do
        @tables = tables
        @checked = Set.new.freeze
      end
      changed
    end
  end

  # @rbs key: untyped
  # @rbs sql: String
  # @rbs return: String
  def cache_sql(key, sql)
    kept = @sql.size < SHAPES ? @sql : @sql.except(@sql.each_key.first)
    @sql = kept.merge(key => sql).freeze
    sql
  end

  # @rbs held: Held
  # @rbs return: bool
  def owned?(held) = held.fiber.equal?(Fiber.current)

  # @rbs [T] (Held held) { () -> T } -> T
  def within(held)
    outer = Fiber[@held_key] #: Held?
    Fiber[@held_key] = held
    begin
      yield
    ensure
      Fiber[@held_key] = outer
    end
  end

  # @rbs [T] (Skyward::ORM::_Connection connection, Integer depth) { () -> T } -> T
  def atomically(connection, depth)
    statements = statements(depth)
    within(Held.new(connection:, fiber: Fiber.current, transaction: true, depth:)) do
      started = false
      settled = false
      begin
        connection.execute(statements.start)
        started = true
        result = yield
        ending(statements, result).each { |sql| connection.execute(sql) }
        settled = true
        result
      ensure
        undo(connection, statements, started) unless settled
      end
    end
  end

  # @rbs depth: Integer
  # @rbs return: Statements
  def statements(depth)
    return TRANSACTION if depth.zero?

    name = "skyward_#{depth}"
    Statements.new(
      start: "SAVEPOINT #{name}",
      commit: ["RELEASE SAVEPOINT #{name}"],
      rollback: ["ROLLBACK TO SAVEPOINT #{name}", "RELEASE SAVEPOINT #{name}"]
    )
  end

  # @rbs statements: Statements
  # @rbs result: untyped
  # @rbs return: Array[String]
  def ending(statements, result) = result.is_a?(Skyward::ORM::Violation) ? statements.rollback : statements.commit

  # @rbs connection: Skyward::ORM::_Connection
  # @rbs statements: Statements
  # @rbs started: bool
  # @rbs return: void
  def undo(connection, statements, started)
    statements.rollback.each { |sql| connection.execute(sql) }
  rescue StandardError
    raise if started
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs row: Class
  # @rbs expressed: Array[Symbol]
  # @rbs return: ^(Array[untyped]) -> untyped
  def build(table, row, expressed)
    prepare(table)
    columns = Skyward::ORM::Statements.by_name(@column_types, table).except(*expressed)
    members = @column_types.columns(row).map do |member|
      member.type == :untyped ? columns.fetch(member.name, member) : member
    end
    Decoders.compile(row, members, members.each_index.to_a, @adapter)
  end

  # @rbs row: Class
  # @rbs columns: Array[Symbol]
  # @rbs return: ^(Array[untyped]) -> untyped
  def query_decoder(row, columns)
    members = @column_types.columns(row)
    unmatched(row, columns, members.map(&:name))
    positions = columns.each_with_index.to_h
    Decoders.compile(row, members, members.map { |member| positions.fetch(member.name) }, @adapter)
  end

  # @rbs sql: String
  # @rbs values: Array[untyped]
  # @rbs return: [Array[Symbol], Array[Array[untyped]]]
  def run(sql, values)
    statement = cached_sql([:query, sql, values.size]) do
      Skyward::ORM::Statements::Placeholders.replace(sql, values.size) { |position| @adapter.placeholder(position) }
    end
    binds = values.map { |value| @adapter.encode(value) }
    Skyward::ORM::Statements::Placeholders.require_scalars(binds, 'Skyward.query')
    result = connection { |checked_out| checked_out.execute2(statement, *binds, prepare: @prepared_statements) }
    [result.fetch(0).map(&:to_sym), result.drop(1)]
  rescue StandardError => e
    violation = violation(e, nil)
    raise unless violation

    raise Skyward::ORM::ViolationError, violation
  end

  # @rbs row: Class
  # @rbs columns: Array[Symbol]
  # @rbs members: Array[Symbol]
  # @rbs return: void
  def unmatched(row, columns, members)
    extra = columns - members
    raise ArgumentError, "#{row} has no member for #{extra.join(', ')}, which the SQL returns" if extra.any?

    missing = members - columns
    raise ArgumentError, "The SQL returns no #{missing.join(', ')} for #{row}" if missing.any?
  end
end
