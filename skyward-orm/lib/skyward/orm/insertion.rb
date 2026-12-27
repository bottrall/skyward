# frozen_string_literal: true

# @rbs generic One
# @rbs generic Many
class Skyward::ORM::Insertion
  # @rbs @table: singleton(Skyward::ORM::Record)
  # @rbs @session: Skyward::ORM::Connection::Session
  # @rbs @returned_row: Class?
  # @rbs @conflict: Skyward::ORM::Statements::Conflict?

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs session: Skyward::ORM::Connection::Session
  # @rbs returned_row: Class?
  # @rbs conflict: Skyward::ORM::Statements::Conflict?
  # @rbs return: void
  def initialize(table, session: Skyward::ORM::Connection::SESSION, returned_row: nil, conflict: nil)
    @table = table
    @session = session
    @returned_row = returned_row
    @conflict = conflict
    freeze
  end

  # @rbs **values: untyped
  # @rbs return: One | Skyward::ORM::Violation
  def insert(**values)
    database = @session.database
    conflict = @conflict
    sql, binds = Skyward::ORM::Statements.insert(database, @table, values, @returned_row, conflict:)
    written = write(database, sql, binds)
    skips = conflict && conflict.set.empty?
    case written
    when Array then skips ? written.first : written.fetch(0)
    else written
    end
  end

  # @rbs **values: untyped
  # @rbs return: One
  def insert!(**values) = Skyward::ORM::Statements.unviolated(insert(**values))

  # @rbs rows: Array[Hash[Symbol, untyped]]
  # @rbs return: Many | Skyward::ORM::Violation
  def insert_all(rows)
    if rows.empty?
      none = @returned_row ? [] : 0 #: untyped
      return none
    end

    database = @session.database
    sql, binds = Skyward::ORM::Statements.insert_all(database, @table, rows, @returned_row, conflict: @conflict)
    write(database, sql, binds)
  end

  # @rbs rows: Array[Hash[Symbol, untyped]]
  # @rbs return: Many
  def insert_all!(rows) = Skyward::ORM::Statements.unviolated(insert_all(rows))

  private

  # @rbs database: Skyward::ORM::Database
  # @rbs sql: String
  # @rbs binds: Array[untyped]
  # @rbs return: untyped
  def write(database, sql, binds)
    row = @returned_row
    row ? database.write_returning(@table, row, sql, binds) : database.write(@table, sql, binds)
  end
end
