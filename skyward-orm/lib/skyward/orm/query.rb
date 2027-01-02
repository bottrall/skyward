# frozen_string_literal: true

# @rbs generic R
class Skyward::ORM::Query
  include Skyward::ORM::Queries::Clauses #[R]

  # @rbs **values: untyped
  # @rbs return: Skyward::ORM::Writes::Modification[R]
  def update(**values)
    raise ArgumentError, "#{@source.table} update needs a column to set, such as update(done: true)" if values.empty?

    require_writable(:update)
    require_narrowed(:update)
    Skyward::ORM::Writes::Modification.new(table_class, @session, ->(database, row) { updating(database, values, row) })
  end

  # @rbs rows: Array[Hash[Symbol, untyped]]
  # @rbs return: Skyward::ORM::Writes::Modification[R]
  def update_each(rows)
    require_writable(:update_each)
    given = rows.dup.freeze
    statement = ->(database, row) { updating_each(database, given, row) }
    Skyward::ORM::Writes::Modification.new(table_class, @session, statement, empty: given.empty?)
  end

  # @rbs return: Skyward::ORM::Writes::Modification[R]
  def delete
    require_writable(:delete)
    require_narrowed(:delete)
    Skyward::ORM::Writes::Modification.new(table_class, @session, ->(database, row) { deleting(database, row) })
  end

  private

  # @rbs return: singleton(Skyward::ORM::Record)
  def table_class = @source.table #: singleton(Skyward::ORM::Record)

  # @rbs return: String
  def target = Skyward::ORM::Statements.aliased(@source.table, @source.alias_name)

  # @rbs method: Symbol
  # @rbs return: void
  def require_writable(method)
    if @source.table.is_a?(Skyward::ORM::Queries::Derived)
      raise ArgumentError, "#{@source.table} can't #{method}: a named query is only read. Write through its table class"
    end

    *others, last = unwritable_clauses
    return unless last

    refused = others.empty? ? last : "#{others.join(', ')} or #{last}"
    raise ArgumentError,
          "#{@source.table} can't #{method} a query with #{refused}, which PostgreSQL and SQLite don't both support"
  end

  # @rbs method: Symbol
  # @rbs return: void
  def require_narrowed(method)
    return unless @narrowed && @conditions.empty?

    raise ArgumentError,
          "#{@source.table} can't #{method} a query with no conditions, which would change every row. " \
          "Narrow it with where or exclude, or start from #{@source.table}.all to change every row."
  end

  # @rbs return: Array[String]
  def unwritable_clauses
    [
      ('with' unless @ctes.empty?),
      ('distinct' if @distinct),
      ('join' unless @joins.empty?),
      ('order' unless @orders.empty?),
      ('group' unless @groups.empty?),
      ('having' unless @having.empty?),
      ('limit' if @limit),
      ('offset' if @offset)
    ].compact
  end

  # @rbs database: Skyward::ORM::Database
  # @rbs values: Hash[Symbol, untyped]
  # @rbs returned_row: Class?
  # @rbs return: [String, Array[untyped]]
  def updating(database, values, returned_row)
    Skyward::ORM::Statements.require_values(database.tables, table_class, values)
    columns = values.keys
    set = Skyward::ORM::Statements.binds(database.adapter, table_class, values)
    changing(database, :update, columns, set, returned_row) do |rendering|
      placeholders = columns.to_h { |column| [column, rendering.placeholder] }
      "UPDATE #{target} SET #{assignments(placeholders)}"
    end
  end

  # @rbs database: Skyward::ORM::Database
  # @rbs rows: Array[Hash[Symbol, untyped]]
  # @rbs returned_row: Class?
  # @rbs return: [String, Array[untyped]]
  def updating_each(database, rows, returned_row)
    adapter = database.adapter
    terms = Skyward::ORM::Queries::Terms
    columns, set = Skyward::ORM::Statements.update_each_values(
      database, table_class, rows, condition_binds: terms.shapes(adapter, @conditions).last.size
    )
    conditions, binds = bound_conditions(adapter, set)
    rendering = Skyward::ORM::Queries::Rendering.new(adapter, @source, [])
    changes = Skyward::ORM::Statements.quote('skyward_changes')
    aliases = columns.each_index.map { |index| Skyward::ORM::Statements.quote("skyward_#{index + 1}") }
    changed = columns.zip(aliases.map { |name| "#{changes}.#{name}" }).to_h
    key = table_class.schema.primary_key
    sql = [
      "WITH #{changes} (#{aliases.join(', ')}) AS (VALUES #{tuples(rendering, columns, rows.size)})",
      "UPDATE #{target} SET #{assignments(changed.except(key))} FROM #{changes}",
      rendering.where([matching(key, changed.fetch(key)), *conditions]),
      (Skyward::ORM::Statements.returning(returned_row) if returned_row)
    ].compact.join(' ')
    [sql, binds]
  end

  # @rbs rendering: Skyward::ORM::Queries::Rendering
  # @rbs columns: Array[Symbol]
  # @rbs count: Integer
  # @rbs return: String
  def tuples(rendering, columns, count)
    given = Array.new(count) { "(#{columns.map { rendering.placeholder }.join(', ')})" }
    [column_typing_row(columns), *given].join(', ')
  end

  # @rbs columns: Array[Symbol]
  # @rbs return: String
  def column_typing_row(columns)
    table = Skyward::ORM::Statements.quote(@source.table.table_name)
    nulls = columns.map { |column| "(SELECT #{Skyward::ORM::Statements.quote(column)} FROM #{table} LIMIT 0)" }
    "(#{nulls.join(', ')})"
  end

  # @rbs changed: Hash[Symbol, String]
  # @rbs return: String
  def assignments(changed)
    changed.map { |column, value| "#{Skyward::ORM::Statements.quote(column)} = #{value}" }.join(', ')
  end

  # @rbs key: Symbol
  # @rbs value: String
  # @rbs return: Skyward::ORM::Queries::Terms::Comparison
  def matching(key, value)
    Skyward::ORM::Queries::Terms::Comparison.new(
      left: own(key), operator: '=', right: Skyward::ORM::Queries::Terms::Raw.new(sql: value)
    )
  end

  # @rbs database: Skyward::ORM::Database
  # @rbs returned_row: Class?
  # @rbs return: [String, Array[untyped]]
  def deleting(database, returned_row)
    changing(database, :delete, [], [], returned_row) do
      "DELETE FROM #{target}"
    end
  end

  # @rbs database: Skyward::ORM::Database
  # @rbs method: Symbol
  # @rbs columns: Array[Symbol]
  # @rbs set: Array[untyped]
  # @rbs returned_row: Class?
  # @rbs &: (Skyward::ORM::Queries::Rendering rendering) -> String
  # @rbs return: [String, Array[untyped]]
  def changing(database, method, columns, set, returned_row)
    conditions, binds = bound_conditions(database.adapter, set)
    sql = database.cached_sql([method, @source, columns, returned_row, conditions]) do
      rendering = Skyward::ORM::Queries::Rendering.new(database.adapter, @source, [])
      [
        yield(rendering),
        rendering.where(conditions),
        (Skyward::ORM::Statements.returning(returned_row) if returned_row)
      ].compact.join(' ')
    end
    [sql, binds]
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs set: Array[untyped]
  # @rbs return: [Array[Skyward::ORM::Queries::Terms::term], Array[untyped]]
  def bound_conditions(adapter, set)
    terms = Skyward::ORM::Queries::Terms
    bindings = terms.bindings(adapter, values: set) { terms.nested_groups(@conditions) }
    conditions, binds = terms.shapes(adapter, @conditions, bindings:)
    [conditions, bindings ? bindings.values : set + binds]
  end
end
