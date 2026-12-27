# frozen_string_literal: true

# @rbs generic R
class Skyward::ORM::Projection
  include Skyward::ORM::Queries::Clauses #[R]

  # @rbs **values: untyped
  # @rbs return: R | Skyward::ORM::Violation
  def insert(**values) = insertion.insert(**values)

  # @rbs **values: untyped
  # @rbs return: R
  def insert!(**values) = insertion.insert!(**values)

  # @rbs rows: Array[Hash[Symbol, untyped]]
  # @rbs return: Array[R] | Skyward::ORM::Violation
  def insert_all(rows) = insertion.insert_all(rows)

  # @rbs rows: Array[Hash[Symbol, untyped]]
  # @rbs return: Array[R]
  def insert_all!(rows) = insertion.insert_all!(rows)

  # @rbs *columns: Symbol
  # @rbs return: Skyward::ORM::Insertion[R?, Array[R]]
  def on_conflict_do_nothing(*columns) = insertion(Skyward::ORM::Statements.do_nothing(@table, columns))

  # @rbs *columns: Symbol
  # @rbs set: Array[Symbol]
  # @rbs return: Skyward::ORM::Insertion[R, Array[R]]
  def on_conflict_do_update(*columns, set:) = insertion(Skyward::ORM::Statements.do_update(@table, columns, set))

  # @rbs **values: untyped
  # @rbs return: Array[R] | Skyward::ORM::Violation
  def update(**values)
    sql, binds = updating(values, @row)
    returning(sql, binds)
  end

  # @rbs **values: untyped
  # @rbs return: Array[R]
  def update!(**values) = Skyward::ORM::Statements.unviolated(update(**values))

  # @rbs return: Array[R] | Skyward::ORM::Violation
  def delete
    sql, binds = deleting(@row)
    returning(sql, binds)
  end

  # @rbs return: Array[R]
  def delete! = Skyward::ORM::Statements.unviolated(delete)

  private

  # @rbs conflict: Skyward::ORM::Statements::Conflict?
  # @rbs return: Skyward::ORM::Insertion[untyped, Array[untyped]]
  def insertion(conflict = nil)
    require_insertable
    Skyward::ORM::Insertion.new(@table, session: @session, returned_row: @row, conflict:)
  end

  # @rbs return: void
  def require_insertable
    refused = [('conditions' if @scope == :narrowed), *clauses].compact
    return if refused.empty?

    raise ArgumentError,
          "#{@table} can't insert through a query with #{listing(refused)}. " \
          "Start from #{@table}.into, with nothing else on it."
  end

  # @rbs sql: String
  # @rbs binds: Array[untyped]
  # @rbs return: Array[untyped] | Skyward::ORM::Violation
  def returning(sql, binds) = @session.database.write_returning(@table, @row, sql, binds)
end
