# frozen_string_literal: true

module Skyward::ORM::Adapters::PostgreSQL
  extend self

  SQL_TYPES = {
    integer: 'bigint',
    float: 'double precision',
    decimal: 'numeric',
    string: 'text',
    boolean: 'boolean',
    date: 'date',
    time: 'timestamptz',
    enum: 'text',
    string_enum: 'text',
    integer_enum: 'bigint',
    uuid: 'uuid',
    bytes: 'bytea',
    int32: 'integer',
    int16: 'smallint',
    json: 'jsonb'
  }.freeze #: Hash[Skyward::ORM::Tables::column_type, String]

  COMPATIBLE_CATALOG_TYPES = {
    integer: %w[bigint integer smallint],
    float: ['double precision', 'real'],
    decimal: ['numeric'],
    string: ['text', 'character varying', 'uuid', 'citext'],
    boolean: ['boolean'],
    date: ['date'],
    time: ['timestamp with time zone', 'timestamp without time zone'],
    enum: ['text', 'character varying'],
    string_enum: ['text', 'character varying'],
    integer_enum: %w[bigint integer smallint],
    uuid: ['uuid'],
    bytes: ['bytea'],
    int32: ['integer'],
    int16: ['smallint'],
    json: %w[jsonb json]
  }.freeze #: Hash[Skyward::ORM::Tables::column_type, Array[String]]

  NARROWEST_COLUMN_TYPES = {
    'bigint' => :integer,
    'integer' => :int32,
    'smallint' => :int16,
    'double precision' => :float,
    'real' => :float,
    'numeric' => :decimal,
    'text' => :string,
    'character varying' => :string,
    'citext' => :string,
    'uuid' => :uuid,
    'bytea' => :bytes,
    'boolean' => :boolean,
    'date' => :date,
    'timestamp with time zone' => :time,
    'timestamp without time zone' => :time,
    'jsonb' => :json,
    'json' => :json
  }.freeze #: Hash[String, Skyward::ORM::Tables::column_type]

  LENGTH_OR_PRECISION = /\(\d+(?:,\d+)?\)/ #: Regexp

  TIME_FORMAT = '%Y-%m-%d %H:%M:%S.%6N' #: String
  TRAILING_ZEROS = /\.?0+\z/ #: Regexp

  CAST_LITERAL = /\A(?<literal>'(?:[^']|'')*')::(?<type>[a-z ]+(?:\[\])?)\z/ #: Regexp
  NUMERIC_TYPE = /\A(?:smallint|integer|bigint|numeric|real|double precision)\z/ #: Regexp

  SPECIAL_FLOATS = {
    'Infinity' => Float::INFINITY,
    '-Infinity' => -Float::INFINITY,
    'NaN' => Float::NAN
  }.freeze #: Hash[String, Float]

  MIGRATION_LOCK = 7_310_420_115 #: Integer

  TRUE_TEXT = 't' #: String
  FALSE_TEXT = 'f' #: String

  VIOLATIONS = {
    '23505' => :unique,
    '23503' => :foreign_key,
    '23502' => :not_null,
    '23514' => :check
  }.freeze #: Hash[String, Skyward::ORM::violation_kind]

  CONSTRAINT_KINDS = {
    'p' => :primary_key,
    'u' => :unique,
    'f' => :foreign_key,
    'c' => :check
  }.freeze #: Hash[String, Skyward::ORM::Catalog::constraint_kind]

  VISIBLE_TABLES = "t.relkind IN ('r', 'p') AND t.relnamespace <> 'pg_catalog'::regnamespace " \
                   'AND pg_table_is_visible(t.oid)' #: String

  COLUMNS = <<~SQL.freeze #: String
    SELECT t.relname, a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull,
      CASE WHEN a.attgenerated = '' THEN pg_get_expr(d.adbin, d.adrelid) END,
      CASE WHEN a.attgenerated <> '' THEN pg_get_expr(d.adbin, d.adrelid) END
    FROM pg_catalog.pg_class AS t
    JOIN pg_catalog.pg_attribute AS a ON a.attrelid = t.oid AND a.attnum > 0 AND NOT a.attisdropped
    LEFT JOIN pg_catalog.pg_attrdef AS d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
    WHERE #{VISIBLE_TABLES}
    ORDER BY t.relname, a.attnum
  SQL

  INDEXES = <<~SQL.freeze #: String
    SELECT t.relname, i.relname, x.indisunique, a.attname, pg_get_indexdef(x.indexrelid)
    FROM pg_catalog.pg_index AS x
    JOIN pg_catalog.pg_class AS t ON t.oid = x.indrelid
    JOIN pg_catalog.pg_class AS i ON i.oid = x.indexrelid
    CROSS JOIN LATERAL unnest(x.indkey::int2[]) WITH ORDINALITY AS k(attnum, position)
    LEFT JOIN pg_catalog.pg_attribute AS a ON a.attrelid = t.oid AND a.attnum = k.attnum
    WHERE #{VISIBLE_TABLES} AND k.position <= x.indnkeyatts AND NOT EXISTS (
      SELECT FROM pg_catalog.pg_constraint AS c WHERE c.conindid = x.indexrelid AND c.contype IN ('p', 'u')
    )
    ORDER BY t.relname, i.relname, k.position
  SQL

  CONSTRAINTS = <<~SQL.freeze #: String
    SELECT t.relname, c.conname, c.contype, a.attname, r.relname, pg_get_constraintdef(c.oid)
    FROM pg_catalog.pg_constraint AS c
    JOIN pg_catalog.pg_class AS t ON t.oid = c.conrelid
    LEFT JOIN pg_catalog.pg_class AS r ON r.oid = c.confrelid
    LEFT JOIN LATERAL unnest(c.conkey) WITH ORDINALITY AS k(attnum, position) ON true
    LEFT JOIN pg_catalog.pg_attribute AS a ON a.attrelid = t.oid AND a.attnum = k.attnum
    WHERE #{VISIBLE_TABLES} AND c.contype IN ('p', 'u', 'f', 'c')
    ORDER BY t.relname, c.conname, k.position
  SQL

  RULES = <<~SQL #: String
    SELECT pg_get_expr(conbin, conrelid) FROM pg_catalog.pg_constraint WHERE conrelid = $1::regclass AND contype = 'c'
  SQL

  # @rbs return: String
  def driver = 'pg'

  # @rbs return: Symbol
  def adapter_name = :postgresql

  # @rbs location: String
  # @rbs return: Skyward::ORM::_Connection
  def connect(location)
    require_close_prepared(PG::Connection)
    connection = PG.connect("postgresql://#{location}")
    # libpq prints every notice the server sends to stderr:
    # https://www.postgresql.org/docs/current/libpq-notice-processing.html
    connection.exec(
      "SET TimeZone = 'UTC'; SET DateStyle = 'ISO'; SET bytea_output = 'hex'; SET client_min_messages = warning"
    )
    Connection.new(connection, Skyward::ORM::Adapters::StatementCache.new)
  end

  # @rbs connection: Module
  # @rbs return: void
  def require_close_prepared(connection)
    return if connection.method_defined?(:close_prepared)

    raise Skyward::Core::BootError,
          'Skyward ORM needs the pg gem 1.6 or later, built against libpq 17 or later, for ' \
          "PG::Connection#close_prepared. Update the pg gem, or the libpq it's built against."
  end

  # @rbs (String _location, Integer size) -> Integer
  def pool_size(_location, size) = size

  # @rbs position: Integer
  # @rbs return: String
  def placeholder(position) = "$#{position}"

  # @rbs return: bool
  def numbered_placeholders? = true

  # @rbs return: Integer
  def bind_limit = 65_535

  # @rbs return: String?
  def unlimited = nil

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs return: String?
  def sql_type(column)
    element = column.element
    element ? "#{SQL_TYPES.fetch(element)}[]" : SQL_TYPES[column.type]
  end

  # @rbs return: String?
  def identity = 'GENERATED ALWAYS AS IDENTITY'

  # @rbs return: bool
  def alters_in_place? = true

  # @rbs return: String
  def begin_transaction = 'BEGIN'

  # @rbs return: String
  def begin_migration = "BEGIN; SELECT pg_advisory_xact_lock(#{MIGRATION_LOCK})"

  # @rbs (Skyward::ORM::_Connection _connection) -> Array[String]
  def foreign_key_violations(_connection) = []

  # @rbs return: String?
  def end_migration = nil

  # @rbs expression: String
  # @rbs return: String
  def default_expression(expression) = expression

  # @rbs digits: String
  # @rbs return: String
  def finite_decimal_default(digits) = digits

  # @rbs default: String
  # @rbs return: String
  def catalog_default(default)
    cast = CAST_LITERAL.match(default)
    return default unless cast

    literal = cast[:literal].to_s
    NUMERIC_TYPE.match?(cast[:type].to_s) ? literal.delete("'") : literal
  end

  # @rbs connection: Skyward::ORM::_Connection
  # @rbs table: Symbol
  # @rbs had: String
  # @rbs wanted: String
  # @rbs return: bool
  def same_rule?(connection, table, had, wanted)
    name = Skyward::ORM::Statements.quote(table)
    connection.execute_batch("BEGIN; CREATE TEMPORARY TABLE #{name} (LIKE #{name})")
    same = same_once_stored?(connection, "pg_temp.#{name}", [had, wanted])
    connection.execute('ROLLBACK')
    same
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs sql_type: String
  # @rbs return: bool
  def compatible?(column, sql_type)
    element = column.element
    return accepts?(column.type, sql_type) unless element

    sql_type.end_with?('[]') && accepts?(element, sql_type.delete_suffix('[]'))
  end

  # @rbs sql_type: String
  # @rbs return: Skyward::ORM::Tables::column_type?
  def column_type(sql_type) = NARROWEST_COLUMN_TYPES[sql_type.sub(LENGTH_OR_PRECISION, '')]

  # @rbs sql: String
  # @rbs return: String
  def collate_decimal(sql) = sql

  # @rbs sql: String
  # @rbs return: String
  def decimal_sum(sql) = "sum(#{sql})"

  # @rbs value: untyped
  # @rbs return: untyped
  def encode(value)
    case value
    when Symbol then value.name
    when BigDecimal then Skyward::ORM::Adapters.decimal_text(value)
    when Time then "#{value.getutc.strftime(TIME_FORMAT).sub(TRAILING_ZEROS, '')}+00"
    else value
    end
  end

  # @rbs bytes: String
  # @rbs return: String
  def encode_bytes(bytes)
    PG::TextEncoder::Bytea.new.encode(bytes) #: String
  end

  # @rbs bytes: String
  # @rbs return: String
  def bytes_literal(bytes) = "'#{encode_bytes(bytes)}'"

  # @rbs column: String
  # @rbs from: String
  # @rbs to: String
  # @rbs return: String
  def conversion(column, from, to)
    case [column_type(from), column_type(to)]
    when %i[string bytes] then "convert_to(#{column}, 'UTF8')"
    when %i[bytes string] then "convert_from(#{column}, 'UTF8')"
    else "#{column}::#{to}"
    end
  end

  # @rbs items: Array[untyped]
  # @rbs return: String
  def encode_array(items)
    PG::TextEncoder::Array.new.encode(
      items.map do |item|
        case item
        when true then TRUE_TEXT
        when false then FALSE_TEXT
        else encode(item)
        end
      end
    ) #: String
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs value: String
  # @rbs return: String
  def decoding(column, value)
    element = column.element
    return scalar(column, value) unless element

    decoded = scalar(column.with(type: element, element: nil), 'item')
    "::PG::TextDecoder::Array.new.decode(#{value}).map { |item| item.nil? ? nil : (#{decoded}).freeze }.freeze"
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs value: untyped
  # @rbs return: untyped
  def decode(column, value) = Skyward::ORM::Adapters.decode(self, column, value)

  # @rbs connection: Skyward::ORM::_Connection
  # @rbs return: Array[Skyward::ORM::Catalog::Table]
  def tables(connection)
    index_rows = connection.execute(INDEXES).group_by(&:first)
    constraint_rows = connection.execute(CONSTRAINTS).group_by(&:first)
    connection.execute(COLUMNS).group_by(&:first).map do |name, rows|
      Skyward::ORM::Catalog::Table.new(
        name: name.to_sym,
        columns: rows.map do |_, column, type, not_null, default, generated|
          Skyward::ORM::Catalog::Column.new(
            name: column.to_sym,
            type:,
            nullable: not_null != TRUE_TEXT,
            default: default && catalog_default(default),
            generated:
          )
        end,
        indexes: indexes(index_rows.fetch(name, [])),
        constraints: constraints(constraint_rows.fetch(name, []))
      )
    end
  end

  # @rbs (StandardError error, Array[Skyward::ORM::Catalog::Table] tables, Symbol? _table)
  #   -> Skyward::ORM::Violation?
  def violation(error, tables, _table)
    result = error.result if error.is_a?(PG::Error)
    kind = VIOLATIONS[result&.error_field(PG::PG_DIAG_SQLSTATE).to_s]
    return unless result && kind

    constraint = result.error_field(PG::PG_DIAG_CONSTRAINT_NAME)
    column = result.error_field(PG::PG_DIAG_COLUMN_NAME)
    Skyward::ORM::Violation.new(
      kind:,
      constraint:,
      columns: if kind == :not_null
                 column ? [column.to_sym] : []
               else
                 constrained(tables, result.error_field(PG::PG_DIAG_TABLE_NAME), constraint)
               end,
      message: result.error_field(PG::PG_DIAG_MESSAGE_PRIMARY).to_s
    )
  end

  private

  # @rbs connection: Skyward::ORM::_Connection
  # @rbs copy: String
  # @rbs checks: Array[String]
  # @rbs return: bool
  def same_once_stored?(connection, copy, checks)
    rules = stored_rules(connection, copy, checks)
    rules.uniq.one? || stored_rules(connection, copy, rules.map { |rule| "CHECK (#{rule})" }).uniq.one?
  rescue PG::SyntaxErrorOrAccessRuleViolation, PG::DataException, PG::FeatureNotSupported
    false
  end

  # @rbs connection: Skyward::ORM::_Connection
  # @rbs copy: String
  # @rbs checks: Array[String]
  # @rbs return: Array[String]
  def stored_rules(connection, copy, checks)
    replacements = checks.each_with_index.flat_map do |check, index|
      ["DROP CONSTRAINT IF EXISTS rule_#{index}", "ADD CONSTRAINT rule_#{index} #{check}"]
    end
    connection.execute_batch("ALTER TABLE #{copy} #{replacements.join(', ')}")
    connection.execute(RULES, [copy]).flatten
  end

  # @rbs type: Skyward::ORM::Tables::column_type
  # @rbs sql_type: String
  # @rbs return: bool
  def accepts?(type, sql_type)
    accepted = COMPATIBLE_CATALOG_TYPES[type]
    accepted.nil? || accepted.include?(sql_type.sub(LENGTH_OR_PRECISION, ''))
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs value: String
  # @rbs return: String
  def scalar(column, value)
    case column.type
    when :integer, :int32, :int16 then "Integer(#{value}, 10)"
    when :float then "::Skyward::ORM::Adapters::PostgreSQL::SPECIAL_FLOATS.fetch(#{value}) { Float(#{value}) }"
    when :decimal then "BigDecimal(#{value})"
    when :boolean then "#{value} == ::Skyward::ORM::Adapters::PostgreSQL::TRUE_TEXT"
    when :date then "::Skyward::ORM::Adapters.read_date(#{value})"
    when :time then "::Time.new(#{value}, in: \"UTC\").getutc"
    when :enum, :string_enum then Skyward::ORM::Adapters.listed(column, value)
    when :integer_enum then Skyward::ORM::Adapters.listed(column, "Integer(#{value}, 10)")
    when :bytes then "::PG::TextDecoder::Bytea.new.decode(#{value}).freeze"
    when :json then "::JSON.parse(#{value}, freeze: true)"
    else "#{value}.freeze"
    end
  end

  # @rbs rows: Array[Array[untyped]]
  # @rbs return: Array[Skyward::ORM::Catalog::Index]
  def indexes(rows)
    rows.group_by { |row| row.fetch(1) }.map do |name, keys|
      Skyward::ORM::Catalog::Index.new(
        name:,
        columns: keys.filter_map { |row| row.fetch(3)&.to_sym },
        unique: keys.fetch(0).fetch(2) == TRUE_TEXT,
        definition: keys.fetch(0).fetch(4)
      )
    end
  end

  # @rbs rows: Array[Array[untyped]]
  # @rbs return: Array[Skyward::ORM::Catalog::Constraint]
  def constraints(rows)
    rows.group_by { |row| row.fetch(1) }.map do |name, keys|
      first = keys.fetch(0)
      Skyward::ORM::Catalog::Constraint.new(
        name:,
        kind: CONSTRAINT_KINDS.fetch(first.fetch(2)),
        columns: keys.filter_map { |row| row.fetch(3)&.to_sym },
        references: first.fetch(4)&.to_sym,
        definition: first.fetch(5)
      )
    end
  end

  # @rbs tables: Array[Skyward::ORM::Catalog::Table]
  # @rbs table: String?
  # @rbs name: String?
  # @rbs return: Array[Symbol]
  def constrained(tables, table, name)
    found = tables.find { |candidate| candidate.name.name == table }
    return [] unless found

    (found.constraints + found.indexes).find { |key| key.name == name }&.columns || []
  end
end
