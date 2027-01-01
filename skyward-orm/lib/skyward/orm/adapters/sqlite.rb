# frozen_string_literal: true

module Skyward::ORM::Adapters::SQLite
  extend self

  MINIMUM_VERSION = Gem::Version.new('3.35') #: Gem::Version

  DECIMAL_COLLATION = 'decimal' #: String
  COLLATE_DECIMAL = " COLLATE #{DECIMAL_COLLATION}".freeze #: String

  MAX_DECIMAL_DIGITS = 1_000 #: Integer

  SQL_TYPES = {
    integer: 'INTEGER',
    float: 'REAL',
    decimal: "TEXT#{COLLATE_DECIMAL}",
    string: 'TEXT',
    boolean: 'INTEGER',
    date: 'TEXT',
    time: 'TEXT',
    enum: 'TEXT',
    string_enum: 'TEXT',
    integer_enum: 'INTEGER',
    uuid: 'TEXT',
    bytes: 'BLOB',
    int32: 'INTEGER',
    int16: 'INTEGER',
    json: 'TEXT',
    array: 'TEXT'
  }.freeze #: Hash[Skyward::ORM::Tables::column_type, String]

  TIME_FORMAT = '%Y-%m-%d %H:%M:%S.%6N' #: String

  SQLITE_CONSTRAINT_CHECK = 275 #: Integer
  SQLITE_CONSTRAINT_FOREIGNKEY = 787 #: Integer
  SQLITE_CONSTRAINT_NOTNULL = 1299 #: Integer
  SQLITE_CONSTRAINT_PRIMARYKEY = 1555 #: Integer
  SQLITE_CONSTRAINT_TRIGGER = 1811 #: Integer
  SQLITE_CONSTRAINT_UNIQUE = 2067 #: Integer

  VIOLATIONS = {
    SQLITE_CONSTRAINT_CHECK => :check,
    SQLITE_CONSTRAINT_FOREIGNKEY => :foreign_key,
    SQLITE_CONSTRAINT_NOTNULL => :not_null,
    SQLITE_CONSTRAINT_PRIMARYKEY => :unique,
    SQLITE_CONSTRAINT_UNIQUE => :unique
  }.freeze #: Hash[Integer, Skyward::ORM::violation_kind]

  RESTRICTED_FOREIGN_KEY = 'FOREIGN KEY constraint failed' #: String

  NUMERIC_AFFINITY_SAFE = %i[boolean date time].freeze #: Array[Skyward::ORM::Tables::column_type]

  RAILS_NUMERIC_NAMES = {
    'BOOLEAN' => :boolean,
    'DATE' => :date,
    'DATETIME' => :time
  }.freeze #: Hash[String, Skyward::ORM::Tables::column_type]
  PRECISION = /\s*\(.*\)\z/ #: Regexp

  AFFINITY_TYPES = {
    integer: :integer,
    real: :float,
    text: :string,
    blob: :bytes
  }.freeze #: Hash[Symbol, Skyward::ORM::Tables::column_type]

  UNIQUE_KINDS = %i[unique primary_key].freeze #: Array[Skyward::ORM::Catalog::constraint_kind]

  BUSY_TIMEOUT_MS = 5000 #: Integer

  VIRTUAL_TABLE_HIDDEN = 1 #: Integer

  COLUMNS = <<~SQL.freeze #: String
    SELECT m.name, m.sql, c.name, c.type, c."notnull", c.pk, c.dflt_value
    FROM sqlite_schema AS m JOIN pragma_table_xinfo(m.name) AS c
    WHERE m.type = 'table' AND m.name NOT LIKE 'sqlite\\_%' ESCAPE '\\' AND c.hidden <> #{VIRTUAL_TABLE_HIDDEN}
    ORDER BY m.name, c.cid
  SQL

  INDEXES = <<~SQL #: String
    SELECT m.name, i.name, i."unique", c.name, s.sql
    FROM sqlite_schema AS m JOIN pragma_index_list(m.name) AS i JOIN pragma_index_info(i.name) AS c
      JOIN sqlite_schema AS s ON s.type = 'index' AND s.name = i.name
    WHERE m.type = 'table' AND i.origin = 'c'
    ORDER BY m.name, i.name, c.seqno
  SQL

  LITERAL = /\A(?:'(?:[^']|'')*'|x'\h*'|[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?|0x\h+|null|true|false)\z/i #: Regexp

  # @rbs return: String
  def driver = 'sqlite3'

  # @rbs return: Symbol
  def adapter_name = :sqlite

  # @rbs location: String
  # @rbs return: Skyward::ORM::_Connection
  def connect(location)
    connection = SQLite3::Database.new(location)
    connection.extended_result_codes = true
    # busy_timeout= holds the GVL while it waits, so the thread holding the lock could never release it:
    # https://github.com/sparklemotion/sqlite3-ruby/pull/443
    connection.busy_handler_timeout = BUSY_TIMEOUT_MS
    connection.execute('PRAGMA foreign_keys = ON')
    require_version(connection.execute('SELECT sqlite_version()').dig(0, 0).to_s)
    log_writes_ahead(connection)
    connection.collation(DECIMAL_COLLATION, DecimalCollation)
    connection.define_aggregator('decimal_sum', DecimalSum.new)
    Connection.new(connection, Skyward::ORM::Adapters::StatementCache.new)
  end

  # @rbs location: String
  # @rbs size: Integer
  # @rbs return: Integer
  def pool_size(location, size) = location == ':memory:' ? 1 : size

  # @rbs version: String
  # @rbs return: void
  def require_version(version)
    return if Gem::Version.new(version) >= MINIMUM_VERSION

    raise Skyward::Core::BootError,
          "Skyward ORM needs SQLite #{MINIMUM_VERSION} or later, for RETURNING, but the sqlite3 gem loaded " \
          "SQLite #{version}. Update the sqlite3 gem, or the SQLite it's built against."
  end

  # @rbs (Integer _position) -> String
  def placeholder(_position) = '?'

  # @rbs return: bool
  def numbered_placeholders? = false

  # @rbs return: Integer
  def bind_limit = 32_766

  # @rbs return: String
  def unlimited = 'LIMIT -1'

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs return: String?
  def sql_type(column) = SQL_TYPES[column.type]

  # @rbs return: String?
  def identity = nil

  # @rbs return: bool
  def alters_in_place? = false

  # @rbs expression: String
  # @rbs return: String
  def default_expression(expression) = "(#{expression})"

  # @rbs digits: String
  # @rbs return: String
  def finite_decimal_default(digits) = "'#{digits}'"

  # @rbs default: String
  # @rbs return: String
  def catalog_default(default) = default

  # @rbs (Skyward::ORM::_Connection _connection, Symbol _table, String had, String wanted) -> bool
  def same_rule?(_connection, _table, had, wanted) = Constraints.same_tokens?(had, wanted)

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs sql_type: String
  # @rbs return: bool
  def compatible?(column, sql_type)
    type = column.type
    return true if type == :untyped

    expected = SQL_TYPES.fetch(type)
    return false unless collates_decimal?(sql_type) == collates_decimal?(expected)

    declared = affinity(sql_type)
    declared == affinity(expected) || (declared == :numeric && NUMERIC_AFFINITY_SAFE.include?(type))
  end

  # @rbs sql_type: String
  # @rbs return: Skyward::ORM::Tables::column_type?
  def column_type(sql_type)
    return if sql_type.empty?
    return :decimal if collates_decimal?(sql_type)

    RAILS_NUMERIC_NAMES[sql_type.upcase.sub(PRECISION, '')] || AFFINITY_TYPES[affinity(sql_type)]
  end

  # @rbs sql: String
  # @rbs return: String
  def collate_decimal(sql) = "CAST(#{sql} AS TEXT)#{COLLATE_DECIMAL}"

  # @rbs sql: String
  # @rbs return: String
  def decimal_sum(sql) = "decimal_sum(#{sql})"

  # @rbs value: untyped
  # @rbs return: untyped
  def encode(value)
    case value
    when true then 1
    when false then 0
    when Symbol then value.name
    when BigDecimal then decimal(value)
    when Time then value.getutc.strftime(TIME_FORMAT)
    when Date then value.iso8601
    else value
    end
  end

  # @rbs bytes: String
  # @rbs return: String
  def encode_bytes(bytes) = bytes.b

  # @rbs bytes: String
  # @rbs return: String
  def bytes_literal(bytes) = "x'#{bytes.unpack1('H*')}'"

  # @rbs column: String
  # @rbs from: String
  # @rbs to: String
  # @rbs return: String
  def conversion(column, from, to)
    case [column_type(from), column_type(to)]
    when %i[string bytes], %i[bytes string] then "CAST(#{column} AS #{to})"
    else column
    end
  end

  # @rbs items: Array[untyped]
  # @rbs return: String
  def encode_array(items)
    JSON.generate(
      items.map do |item|
        case item
        when true, false then item
        else encode(item)
        end
      end
    )
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs value: String
  # @rbs return: String
  def decoding(column, value)
    element = column.element
    return scalar(column, value) unless element

    "(::Array.try_convert(::JSON.parse(#{value})) || raise(::TypeError, \"\#{#{value}} isn't a JSON array\"))" \
      ".map { |item| (#{item(column.with(type: element, element: nil), 'item')}).freeze }.freeze"
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs value: untyped
  # @rbs return: untyped
  def decode(column, value) = Skyward::ORM::Adapters.decode(self, column, value)

  # @rbs connection: Skyward::ORM::_Connection
  # @rbs return: Array[Skyward::ORM::Catalog::Table]
  def tables(connection)
    index_rows = connection.execute(INDEXES).group_by(&:first)
    connection.execute(COLUMNS).group_by(&:first).map do |name, rows|
      sql = rows.fetch(0).fetch(1)
      generated = Constraints.generated(sql)
      collations = Constraints.collations(sql)
      columns = rows.map do |_, _, column, type, not_null, primary_key, default|
        Skyward::ORM::Catalog::Column.new(
          name: column.to_sym,
          type: collated(type, collations[column.to_sym]),
          # SQLite lets a primary key hold NULL, a bug it keeps for compatibility, so it doesn't report one as NOT NULL:
          # https://www.sqlite.org/quirks.html#primary_keys_can_sometimes_contain_nulls
          nullable: not_null.zero? && primary_key.zero?,
          default: as_written(default),
          generated: generated[column.to_sym]
        )
      end
      Skyward::ORM::Catalog::Table.new(
        name: name.to_sym,
        columns:,
        indexes: indexes(index_rows.fetch(name, [])),
        constraints: Constraints.read(sql, columns.map(&:name))
      )
    end
  end

  # @rbs return: String
  def begin_transaction = 'BEGIN IMMEDIATE'

  # The PRAGMA does nothing inside a transaction, so it can't follow the BEGIN:
  # https://www.sqlite.org/pragma.html#pragma_foreign_keys
  # @rbs return: String
  def begin_migration = 'PRAGMA foreign_keys = OFF; BEGIN IMMEDIATE'

  # @rbs connection: Skyward::ORM::_Connection
  # @rbs return: Array[String]
  def foreign_key_violations(connection)
    connection.execute('PRAGMA foreign_key_check').map do |table, rowid, parent, key|
      "#{table} row #{rowid} refers to a missing #{parent} row (foreign key #{key})"
    end
  end

  # @rbs return: String
  def end_migration = 'PRAGMA foreign_keys = ON'

  # @rbs error: StandardError
  # @rbs tables: Array[Skyward::ORM::Catalog::Table]
  # @rbs table: Symbol?
  # @rbs return: Skyward::ORM::Violation?
  def violation(error, tables, table)
    return unless error.is_a?(SQLite3::ConstraintException)

    message = error.message
    # SQLite enforces ON DELETE RESTRICT with a trigger, so only the message tells it from a trigger of the app's:
    # https://github.com/tada5hi/typeorm-extension/issues/1491
    restricted = error.code == SQLITE_CONSTRAINT_TRIGGER && message == RESTRICTED_FOREIGN_KEY
    case restricted ? :foreign_key : VIOLATIONS[error.code]
    when :unique then unique(message, tables)
    when :not_null then Skyward::ORM::Violation.new(
      kind: :not_null,
      constraint: nil,
      columns: failed_columns(message).last,
      message:
    )
    when :check then check(message, tables, table)
    when :foreign_key then foreign_key(message, tables, table)
    end
  end

  private

  # @rbs database: SQLite3::Database[SQLite3::result_as_array]
  # @rbs return: void
  def log_writes_ahead(database)
    # The gem's SQLite syncs a write-ahead log only at a checkpoint, so a power cut could lose committed writes:
    # https://github.com/sparklemotion/sqlite3-ruby/pull/408
    database.execute('PRAGMA synchronous = FULL')
    database.execute('PRAGMA journal_mode = WAL')
  rescue SQLite3::BusyException, SQLite3::ReadOnlyException
    nil
  end

  # @rbs value: BigDecimal
  # @rbs return: String
  def decimal(value)
    digits = value.precision
    if digits > MAX_DECIMAL_DIGITS
      raise ArgumentError, "SQLite takes a BigDecimal of at most #{MAX_DECIMAL_DIGITS} digits, not #{digits}"
    end

    Skyward::ORM::Adapters.decimal_text(value)
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs value: String
  # @rbs return: String
  def scalar(column, value)
    case column.type
    when :boolean then "#{value} != 0"
    when :decimal then "BigDecimal(#{value})"
    when :date then "::Skyward::ORM::Adapters.read_date(#{value})"
    when :time then "::Time.new(#{value}, in: \"UTC\")"
    when :enum, :string_enum, :integer_enum then Skyward::ORM::Adapters.listed(column, value)
    when :bytes then "#{value}.b.freeze"
    when :json then "::JSON.parse(#{value}, freeze: true)"
    else "#{value}.freeze"
    end
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs value: String
  # @rbs return: String
  def item(column, value)
    case column.type
    when :boolean then value
    when :float then "Float(#{value})"
    when :enum, :string_enum, :integer_enum then "#{value}.nil? ? nil : #{scalar(column, value)}"
    else scalar(column, value)
    end
  end

  # @rbs sql_type: String
  # @rbs return: bool
  def collates_decimal?(sql_type) = sql_type.end_with?(COLLATE_DECIMAL)

  # @rbs sql_type: String
  # @rbs collation: String?
  # @rbs return: String
  def collated(sql_type, collation)
    affinity(sql_type) == :text && collation&.casecmp?(DECIMAL_COLLATION) ? "#{sql_type}#{COLLATE_DECIMAL}" : sql_type
  end

  # @rbs sql_type: String
  # @rbs return: Symbol
  def affinity(sql_type)
    declared = sql_type.upcase
    if declared.include?('INT') then :integer
    elsif declared.match?(/CHAR|CLOB|TEXT/) then :text
    elsif declared.empty? || declared.include?('BLOB') then :blob
    elsif declared.match?(/REAL|FLOA|DOUB/) then :real
    else :numeric
    end
  end

  # @rbs rows: Array[Array[untyped]]
  # @rbs return: Array[Skyward::ORM::Catalog::Index]
  def indexes(rows)
    rows.group_by { |row| row.fetch(1) }.map do |name, columns|
      Skyward::ORM::Catalog::Index.new(
        name:,
        columns: columns.filter_map { |row| row.fetch(3)&.to_sym },
        unique: columns.fetch(0).fetch(2) == 1,
        definition: columns.fetch(0).fetch(4)
      )
    end
  end

  # @rbs default: String?
  # @rbs return: String?
  def as_written(default) = default.nil? || default.match?(LITERAL) ? default : "(#{default})"

  # @rbs message: String
  # @rbs tables: Array[Skyward::ORM::Catalog::Table]
  # @rbs return: Skyward::ORM::Violation
  def unique(message, tables)
    index = detail(message)[/\Aindex '(.*)'\z/, 1]
    if index
      found = tables.flat_map(&:indexes).find { |candidate| candidate.name == index }
      return Skyward::ORM::Violation.new(kind: :unique, constraint: index, columns: found&.columns || [], message:)
    end

    table, columns = failed_columns(message)
    written = tables.select { |candidate| candidate.name == table }
    constraints = written.flat_map(&:constraints).select { |constraint| UNIQUE_KINDS.include?(constraint.kind) }
    keys = constraints + written.flat_map(&:indexes).select(&:unique)
    key = keys.find { |candidate| candidate.columns.sort == columns.sort }
    Skyward::ORM::Violation.new(kind: :unique, constraint: key&.name, columns:, message:)
  end

  # @rbs message: String
  # @rbs tables: Array[Skyward::ORM::Catalog::Table]
  # @rbs table: Symbol?
  # @rbs return: Skyward::ORM::Violation
  def check(message, tables, table)
    name = detail(message)
    written = tables.select { |candidate| table.nil? || candidate.name == table }
    found = written.flat_map(&:constraints).find do |constraint|
      constraint.kind == :check && constraint.name == name
    end
    Skyward::ORM::Violation.new(kind: :check, constraint: name, columns: found&.columns || [], message:)
  end

  # @rbs message: String
  # @rbs tables: Array[Skyward::ORM::Catalog::Table]
  # @rbs table: Symbol?
  # @rbs return: Skyward::ORM::Violation
  def foreign_key(message, tables, table)
    keys = tables.flat_map do |candidate|
      candidate.constraints.select do |constraint|
        constraint.kind == :foreign_key &&
          (table.nil? || candidate.name == table || constraint.references == table)
      end
    end
    key = keys.first if keys.one?
    Skyward::ORM::Violation.new(kind: :foreign_key, constraint: key&.name, columns: key&.columns || [], message:)
  end

  # @rbs message: String
  # @rbs return: [Symbol, Array[Symbol]]
  def failed_columns(message)
    names = detail(message).split(', ').map { |name| name.split('.', 2) }
    [names.fetch(0).fetch(0).to_sym, names.map { |name| name.fetch(-1).to_sym }]
  end

  # @rbs message: String
  # @rbs return: String
  def detail(message) = message.split(': ', 2).last.to_s
end
