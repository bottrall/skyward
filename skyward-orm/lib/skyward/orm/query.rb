# frozen_string_literal: true

# @rbs generic R
class Skyward::ORM::Query
  include Skyward::ORM::Queries::Clauses #[R]

  # @rbs **values: untyped
  # @rbs return: Skyward::ORM::Writes::Modification[R]
  def update(**values)
    raise ArgumentError, "#{@table} update needs a column to set, such as update(done: true)" if values.empty?

    require_writable(:update)
    Skyward::ORM::Writes::Modification.new(@table, @session, ->(database, row) { updating(database, values, row) })
  end

  # @rbs return: Skyward::ORM::Writes::Modification[R]
  def delete
    require_writable(:delete)
    Skyward::ORM::Writes::Modification.new(@table, @session, ->(database, row) { deleting(database, row) })
  end

  private

  # @rbs method: Symbol
  # @rbs return: void
  def require_writable(method)
    *others, last = unwritable_clauses
    if last
      refused = others.empty? ? last : "#{others.join(', ')} or #{last}"
      raise ArgumentError,
            "#{@table} can't #{method} a query with #{refused}, which PostgreSQL and SQLite don't both support"
    end
    return unless @narrowed && @conditions.empty?

    raise ArgumentError,
          "#{@table} can't #{method} a query with no conditions, which would change every row. " \
          "Narrow it with where or exclude, or start from #{@table}.all to change every row."
  end

  # @rbs return: Array[String]
  def unwritable_clauses
    [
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
    Skyward::ORM::Statements.require_values(database.tables, @table, values)
    columns = values.keys
    set = Skyward::ORM::Statements.binds(database.adapter, @table, values)
    changing(database, :update, columns, set, returned_row) do |rendering|
      assignments = columns.map { |column| "#{Skyward::ORM::Statements.quote(column)} = #{rendering.placeholder}" }
      "UPDATE #{Skyward::ORM::Statements.aliased(@table, @alias_name)} SET #{assignments.join(', ')}"
    end
  end

  # @rbs database: Skyward::ORM::Database
  # @rbs returned_row: Class?
  # @rbs return: [String, Array[untyped]]
  def deleting(database, returned_row)
    changing(database, :delete, [], [], returned_row) do
      "DELETE FROM #{Skyward::ORM::Statements.aliased(@table, @alias_name)}"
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
    terms = Skyward::ORM::Queries::Terms
    bindings = terms.bindings(database.adapter, values: set) { terms.nested_groups(@conditions) }
    conditions, binds = terms.shapes(database.adapter, @conditions, bindings:)
    sql = database.cached_sql([method, @table, @alias_name, columns, returned_row, conditions]) do
      rendering = Skyward::ORM::Queries::Rendering.new(database.adapter, @table, [], alias_name: @alias_name)
      [
        yield(rendering),
        rendering.where(conditions),
        (Skyward::ORM::Statements.returning(returned_row) if returned_row)
      ].compact.join(' ')
    end
    [sql, bindings ? bindings.values : set + binds]
  end
end
