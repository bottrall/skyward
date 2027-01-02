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
    tables = database.tables
    columns = values.keys
    require_values(tables, table, values)
    require_present(table, columns, generated(tables, table), "#{table}.insert")
    require_resolvable(columns, conflict, "#{table}.insert") if conflict
    sql = database.cached_sql([:insert, table, columns, returned_row, conflict]) do
      inserted = if columns.empty? then "INSERT INTO #{quote(table.table_name)} DEFAULT VALUES"
                 else insertion(adapter, table, columns, 1)
                 end
      completed(inserted, conflict, returned_row)
    end
    [sql, binds(adapter, table, values)]
  end

  # @rbs database: Skyward::ORM::Database
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs rows: Array[Hash[Symbol, untyped]]
  # @rbs returned_row: Class?
  # @rbs conflict: Conflict?
  # @rbs return: [String, Array[untyped]]
  def insert_all(database, table, rows, returned_row, conflict: nil)
    adapter = database.adapter
    columns = rows.fetch(0).keys
    if columns.empty?
      raise ArgumentError, "#{table}.insert_all row 0 has no columns. Use #{table}.insert for a row of defaults."
    end

    require_bindable(adapter, table, rows.size, columns.size)
    generated = generated(database.tables, table)
    require_rows(generated, table, :insert_all, columns, rows)
    require_present(table, columns, generated, "#{table}.insert_all row 0")
    require_resolvable(columns, conflict, "#{table}.insert_all row 0") if conflict
    [completed(insertion(adapter, table, columns, rows.size), conflict, returned_row),
     row_binds(adapter, table, columns, rows)]
  end

  # @rbs database: Skyward::ORM::Database
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs rows: Array[Hash[Symbol, untyped]]
  # @rbs condition_binds: Integer
  # @rbs return: [Array[Symbol], Array[untyped]]
  def update_each_values(database, table, rows, condition_binds: 0)
    adapter = database.adapter
    columns = rows.fetch(0).keys
    key = table.schema.primary_key
    require_settable(table, key, columns)
    require_bindable(adapter, table, rows.size, columns.size, method: :update_each, condition_binds:)
    require_rows(generated(database.tables, table), table, :update_each, columns, rows)
    require_distinct(adapter, table, key, rows)
    [columns, row_binds(adapter, table, columns, rows)]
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
            "#{table} on_conflict_do_update needs the columns that conflict and the ones to set, " \
            'such as on_conflict_do_update(:email, set: [:name])'
    end

    require_columns(table, columns + set)
    Conflict.new(columns:, set: set.dup.freeze)
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs values: Hash[Symbol, untyped]
  # @rbs return: Array[untyped]
  def binds(adapter, table, values)
    columns = table.schema.columns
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

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs conditions: Hash[Symbol, untyped]
  # @rbs return: void
  def require_conditions(table, conditions)
    refused = refusal(table, conditions) do |column, value|
      Skyward::ORM::Tables::Values.mismatch(table, column, value)
    end
    raise ArgumentError, refused if refused
  end

  # @rbs tables: Array[Skyward::ORM::Catalog::Table]
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs values: Hash[Symbol, untyped]
  # @rbs return: void
  def require_values(tables, table, values)
    refused = unwritable(generated(tables, table), table, values)
    raise ArgumentError, refused if refused
  end

  # @rbs row: Class
  # @rbs return: String
  def returning(row) = "RETURNING #{quote_list(Skyward::ORM::Tables::Columns.names(row))}"

  # @rbs name: Symbol | String
  # @rbs return: String
  def quote(name) = %("#{name.to_s.gsub('"', '""')}")

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs alias_name: Symbol?
  # @rbs return: Symbol
  def sql_name(table, alias_name) = alias_name || table.table_name

  # @rbs join: Skyward::ORM::Queries::Clauses::Join
  # @rbs return: Symbol
  def join_name(join) = sql_name(join.table, join.alias_name)

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs alias_name: Symbol?
  # @rbs joins: Array[Skyward::ORM::Queries::Clauses::Join]
  # @rbs return: Array[Symbol]
  def sql_names(table, alias_name, joins)
    [sql_name(table, alias_name), *joins.map { |join| join_name(join) }]
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs alias_name: Symbol?
  # @rbs return: String
  def described(table, alias_name) = alias_name ? "#{table} as #{alias_name.inspect}" : table.to_s

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs alias_name: Symbol?
  # @rbs return: String
  def aliased(table, alias_name)
    quoted = quote(table.table_name)
    alias_name ? "#{quoted} AS #{quote(alias_name)}" : quoted
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs name: Symbol
  # @rbs alias_name: Symbol?
  # @rbs return: Skyward::ORM::Expression[untyped]
  def column_expression(table, name, alias_name)
    require_columns(table, [name])
    Skyward::ORM::Expression.new(
      Skyward::ORM::Queries::Terms::Column.new(table:, name:, qualified: true, alias_name:)
    )
  end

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

  # @rbs generated: Array[Symbol]
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs method: Symbol
  # @rbs columns: Array[Symbol]
  # @rbs rows: Array[Hash[Symbol, untyped]]
  # @rbs return: void
  def require_rows(generated, table, method, columns, rows)
    rows.each_with_index do |row, index|
      subject = "#{table}.#{method} row #{index}"
      require_alike(subject, columns, row.keys)
      refused = unwritable(generated, table, row)
      raise ArgumentError, "#{subject}: #{refused}" if refused
    end
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs columns: Array[Symbol]
  # @rbs rows: Array[Hash[Symbol, untyped]]
  # @rbs return: Array[untyped]
  def row_binds(adapter, table, columns, rows)
    named = table.schema.columns
    rows.flat_map { |row| columns.map { |column| encode(adapter, named.fetch(column), row.fetch(column)) } }
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs key: Symbol
  # @rbs columns: Array[Symbol]
  # @rbs return: void
  def require_settable(table, key, columns)
    subject = "#{table}.update_each row 0"
    raise ArgumentError, "#{subject} needs #{key}, the primary key it matches" unless columns.include?(key)
    raise ArgumentError, "#{subject} needs a column to set besides #{key}" if columns.one?
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs key: Symbol
  # @rbs rows: Array[Hash[Symbol, untyped]]
  # @rbs return: void
  def require_distinct(adapter, table, key, rows)
    column = table.schema.columns.fetch(key)
    _, repeated = rows.map { |row| row.fetch(key) }
                      .group_by { |value| identity(column.type, encode(adapter, column, value)) }
                      .find { |_, values| values.size > 1 }
    return unless repeated

    raise ArgumentError, "#{table}.update_each gives #{key} #{repeated.first.inspect} more than once"
  end

  # @rbs type: Skyward::ORM::Tables::column_type
  # @rbs encoded: untyped
  # @rbs return: untyped
  def identity(type, encoded) = type == :uuid ? encoded.downcase : encoded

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
    known = table.schema.columns.keys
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

  # @rbs generated: Array[Symbol]
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs values: Hash[Symbol, untyped]
  # @rbs return: String?
  def unwritable(generated, table, values)
    written = (values.keys & generated).first
    return "#{table}.#{written} is generated by the database, so it can't be written" if written

    refusal(table, values) do |column, value|
      Skyward::ORM::Tables::Values.write_mismatch(table, column, value)
    end
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs values: Hash[Symbol, untyped]
  # @rbs &: (Skyward::ORM::Tables::Column column, untyped value) -> String?
  # @rbs return: String?
  def refusal(table, values)
    refused = unknown(table, values.keys)
    return refused if refused

    columns = table.schema.columns
    values.filter_map { |name, value| yield(columns.fetch(name), value) }.first
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs given: Array[Symbol]
  # @rbs generated: Array[Symbol]
  # @rbs subject: String
  # @rbs return: void
  def require_present(table, given, generated, subject)
    schema = table.schema
    required = schema.columns.values.reject do |column|
      Skyward::ORM::Tables::Columns.optional?(schema, column) || generated.include?(column.name)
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
  # @rbs method: Symbol
  # @rbs condition_binds: Integer
  # @rbs return: void
  def require_bindable(adapter, table, rows, columns, method: :insert_all, condition_binds: 0)
    limit = adapter.bind_limit
    binds = (rows * columns) + condition_binds
    return if binds <= limit

    conditions = " and #{condition_binds} in its conditions" if condition_binds.positive?
    raise ArgumentError,
          "#{table}.#{method} binds #{binds} values, #{columns} for each of #{rows} rows#{conditions}, but the " \
          "database binds at most #{limit} in one statement. Split the rows, in a Skyward.transaction if they " \
          'must land together.'
  end
end
