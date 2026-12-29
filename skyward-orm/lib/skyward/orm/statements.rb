# frozen_string_literal: true

module Skyward::ORM::Statements
  extend self

  Conflict = Data.define(
    :columns, #: Array[Symbol]
    :set #: Array[Symbol]
  )

  # @rbs database: Skyward::ORM::Database
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs values: Hash[Symbol, untyped]
  # @rbs returned_row: Class?
  # @rbs conflict: Conflict?
  # @rbs return: [String, Array[untyped]]
  def insert(database, table, values, returned_row, conflict: nil)
    adapter = database.adapter
    column_types = database.column_types
    tables = database.tables
    columns = values.keys
    require_values(column_types, tables, table, values)
    require_present(table, column_types.columns(table), columns, generated(tables, table), "#{table}.insert")
    require_resolvable(columns, conflict, "#{table}.insert") if conflict
    sql = database.cached_sql([:insert, table, columns, returned_row, conflict]) do
      inserted = if columns.empty? then "INSERT INTO #{quote(table.table_name)} DEFAULT VALUES"
                 else insertion(adapter, table, columns, 1)
                 end
      completed(inserted, conflict, returned_row)
    end
    [sql, binds(adapter, column_types, table, values)]
  end

  # @rbs database: Skyward::ORM::Database
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs rows: Array[Hash[Symbol, untyped]]
  # @rbs returned_row: Class?
  # @rbs conflict: Conflict?
  # @rbs return: [String, Array[untyped]]
  def insert_all(database, table, rows, returned_row, conflict: nil)
    adapter = database.adapter
    column_types = database.column_types
    columns = rows.fetch(0).keys
    if columns.empty?
      raise ArgumentError, "#{table}.insert_all row 0 has no columns. Use #{table}.insert for a row of defaults."
    end

    require_bindable(adapter, table, rows.size, columns.size)
    generated = generated(database.tables, table)
    rows.each_with_index do |row, index|
      subject = "#{table}.insert_all row #{index}"
      require_alike(subject, columns, row.keys)
      refused = unwritable(column_types, generated, table, row)
      raise ArgumentError, "#{subject}: #{refused}" if refused
    end
    require_present(table, column_types.columns(table), columns, generated, "#{table}.insert_all row 0")
    require_resolvable(columns, conflict, "#{table}.insert_all row 0") if conflict
    named = by_name(column_types, table)
    [
      completed(insertion(adapter, table, columns, rows.size), conflict, returned_row),
      rows.flat_map { |row| columns.map { |column| encode(adapter, named.fetch(column), row.fetch(column)) } }
    ]
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs columns: Array[Symbol]
  # @rbs return: Conflict
  def do_nothing(table, columns)
    require_columns(table, columns)
    Conflict.new(columns:, set: [])
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs columns: Array[Symbol]
  # @rbs set: Array[Symbol]
  # @rbs return: Conflict
  def do_update(table, columns, set)
    if columns.empty? || set.empty?
      raise ArgumentError,
            "#{table}.on_conflict_do_update needs the columns that conflict and the ones to set, " \
            'such as on_conflict_do_update(:email, set: [:name])'
    end

    require_columns(table, columns + set)
    Conflict.new(columns:, set: set.dup.freeze)
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs column_types: Skyward::ORM::Tables::ColumnTypes
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs values: Hash[Symbol, untyped]
  # @rbs return: Array[untyped]
  def binds(adapter, column_types, table, values)
    columns = by_name(column_types, table)
    values.map { |name, value| encode(adapter, columns.fetch(name), value) }
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs value: untyped
  # @rbs return: untyped
  def encode(adapter, column, value)
    return if value.nil?

    case column.type
    when :json then JSON.generate(value)
    when :bytes then adapter.encode_bytes(value)
    when :array then adapter.encode_array(value.map { |item| exact(column.element, item) })
    else adapter.encode(exact(column.type, value))
    end
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs columns: Array[Symbol]
  # @rbs return: void
  def require_columns(table, columns)
    refused = unknown(table, columns)
    raise ArgumentError, refused if refused
  end

  # @rbs column_types: Skyward::ORM::Tables::ColumnTypes
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs conditions: Hash[Symbol, untyped]
  # @rbs return: void
  def require_conditions(column_types, table, conditions)
    refused = refusal(column_types, table, conditions) do |column, value|
      Skyward::ORM::Tables::Values.mismatch(table, column, value)
    end
    raise ArgumentError, refused if refused
  end

  # @rbs column_types: Skyward::ORM::Tables::ColumnTypes
  # @rbs tables: Array[Skyward::ORM::Catalog::Table]
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs values: Hash[Symbol, untyped]
  # @rbs return: void
  def require_values(column_types, tables, table, values)
    refused = unwritable(column_types, generated(tables, table), table, values)
    raise ArgumentError, refused if refused
  end

  # @rbs column_types: Skyward::ORM::Tables::ColumnTypes
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs return: Hash[Symbol, Skyward::ORM::Tables::Column]
  def by_name(column_types, table) = column_types.columns(table).to_h { |column| [column.name, column] }

  # @rbs row: Class
  # @rbs return: String
  def returning(row) = "RETURNING #{quote_list(Skyward::ORM::Tables::Members.of(row))}"

  # @rbs name: Symbol | String
  # @rbs return: String
  def quote(name) = %("#{name.to_s.gsub('"', '""')}")

  # @rbs names: Array[Symbol]
  # @rbs return: String
  def quote_list(names) = names.map { |name| quote(name) }.join(', ')

  # @rbs [T] (T | Skyward::ORM::Violation written) -> T
  def unviolated(written)
    case written
    when Skyward::ORM::Violation then raise Skyward::ORM::ViolationError, written
    else written
    end
  end

  private

  # @rbs type: Skyward::ORM::Tables::column_type?
  # @rbs value: untyped
  # @rbs return: untyped
  def exact(type, value) = type == :decimal && value.is_a?(Integer) ? BigDecimal(value) : value

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs columns: Array[Symbol]
  # @rbs rows: Integer
  # @rbs return: String
  def insertion(adapter, table, columns, rows)
    tuples = Array.new(rows * columns.size) { |index| adapter.placeholder(index + 1) }
                  .each_slice(columns.size).map { |placeholders| "(#{placeholders.join(', ')})" }
    "INSERT INTO #{quote(table.table_name)} (#{quote_list(columns)}) " \
      "VALUES #{tuples.join(', ')}"
  end

  # @rbs inserted: String
  # @rbs conflict: Conflict?
  # @rbs returned_row: Class?
  # @rbs return: String
  def completed(inserted, conflict, returned_row)
    [inserted, (resolution(conflict) if conflict), (returning(returned_row) if returned_row)].compact.join(' ')
  end

  # @rbs conflict: Conflict
  # @rbs return: String
  def resolution(conflict)
    target = " (#{quote_list(conflict.columns)})" unless conflict.columns.empty?
    assignments = conflict.set.map { |column| "#{quote(column)} = excluded.#{quote(column)}" }
    "ON CONFLICT#{target} DO #{assignments.empty? ? 'NOTHING' : "UPDATE SET #{assignments.join(', ')}"}"
  end

  # @rbs columns: Array[Symbol]
  # @rbs conflict: Conflict
  # @rbs subject: String
  # @rbs return: void
  def require_resolvable(columns, conflict, subject)
    unset = conflict.set - columns
    raise ArgumentError, "#{subject} needs #{unset.join(', ')}, which on_conflict_do_update sets" unless unset.empty?
    return unless columns.empty?

    raise ArgumentError, "#{subject} has no columns, and SQLite doesn't support ON CONFLICT for a row of defaults"
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs columns: Array[Symbol]
  # @rbs return: String?
  def unknown(table, columns)
    known = table.schema.columns
    name = (columns - known).first #: Symbol?
    return unless name

    suggestion = Skyward::Core::Diagnostics::Suggestion.closest(name.to_s, known.map(&:to_s))
    "#{table} has no column #{name}.#{" Did you mean #{suggestion}?" if suggestion}"
  end

  # @rbs tables: Array[Skyward::ORM::Catalog::Table]
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs return: Array[Symbol]
  def generated(tables, table)
    found = tables.find { |candidate| candidate.name == table.table_name }
    found ? found.columns.filter_map { |column| column.name if column.generated } : []
  end

  # @rbs column_types: Skyward::ORM::Tables::ColumnTypes
  # @rbs generated: Array[Symbol]
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs values: Hash[Symbol, untyped]
  # @rbs return: String?
  def unwritable(column_types, generated, table, values)
    written = (values.keys & generated).first
    return "#{table}.#{written} is generated by the database, so it can't be written" if written

    refusal(column_types, table, values) do |column, value|
      Skyward::ORM::Tables::Values.write_mismatch(table, column, value)
    end
  end

  # @rbs column_types: Skyward::ORM::Tables::ColumnTypes
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs values: Hash[Symbol, untyped]
  # @rbs &: (Skyward::ORM::Tables::Column column, untyped value) -> String?
  # @rbs return: String?
  def refusal(column_types, table, values)
    refused = unknown(table, values.keys)
    return refused if refused

    columns = by_name(column_types, table)
    values.filter_map { |name, value| yield(columns.fetch(name), value) }.first
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs columns: Array[Skyward::ORM::Tables::Column]
  # @rbs given: Array[Symbol]
  # @rbs generated: Array[Symbol]
  # @rbs subject: String
  # @rbs return: void
  def require_present(table, columns, given, generated, subject)
    schema = table.schema
    required = columns.reject do |column|
      column.nullable || column.type == :untyped || column.name == schema.primary_key ||
        schema.defaults.key?(column.name) || generated.include?(column.name)
    end
    missing = required.map(&:name) - given
    return if missing.empty?

    raise ArgumentError,
          "#{subject} needs #{missing.join(', ')}: a column that can't be NULL and has no default needs a value"
  end

  # @rbs subject: String
  # @rbs columns: Array[Symbol]
  # @rbs given: Array[Symbol]
  # @rbs return: void
  def require_alike(subject, columns, given)
    differences = { 'has' => given - columns, 'lacks' => columns - given }.reject { |_, names| names.empty? }
    return if differences.empty?

    raise ArgumentError,
          "#{subject} #{differences.map { |verb, names| "#{verb} #{names.join(', ')}" }.join(' and ')}, " \
          'unlike row 0: every row needs the same columns'
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs rows: Integer
  # @rbs columns: Integer
  # @rbs return: void
  def require_bindable(adapter, table, rows, columns)
    limit = adapter.bind_limit
    binds = rows * columns
    return if binds <= limit

    raise ArgumentError,
          "#{table}.insert_all binds #{binds} values, #{columns} for each of #{rows} rows, but the " \
          "database binds at most #{limit} in one statement. Split the rows, in a Skyward.transaction if they " \
          'must land together.'
  end
end
