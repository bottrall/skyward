# frozen_string_literal: true

# @rbs generic R
class Skyward::ORM::Writes::Modification
  # @rbs!
  #   type statement = ^(Skyward::ORM::Database database, Class? returned_row) -> [String, Array[untyped]]

  # @rbs @table: singleton(Skyward::ORM::Record)
  # @rbs @session: Skyward::ORM::Connection::Session
  # @rbs @statement: statement
  # @rbs @empty: bool

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs session: Skyward::ORM::Connection::Session
  # @rbs statement: statement
  # @rbs empty: bool
  # @rbs return: void
  def initialize(table, session, statement, empty: false)
    @table = table
    @session = session
    @statement = statement
    @empty = empty
    freeze
  end

  # @rbs () -> Skyward::ORM::Writes::Returning[Array[R]]
  #    | [S] (Skyward::ORM::_Row[S] row) -> Skyward::ORM::Writes::Returning[Array[S]]
  def returning(row = nil)
    returned_row = row || @table #: Class
    Skyward::ORM::Statements.require_columns(@table, Skyward::ORM::Tables::Columns.names(returned_row))
    Skyward::ORM::Writes::Returning.new(-> { @empty ? [] : write(returned_row) })
  end

  # @rbs return: Integer | Skyward::ORM::Violation
  def run = @empty ? 0 : write(nil)

  # @rbs return: Integer
  def run! = Skyward::ORM::Statements.unviolated(run)

  private

  # @rbs returned_row: Class?
  # @rbs return: untyped
  def write(returned_row)
    database = @session.database
    sql, binds = @statement.call(database, returned_row)
    database.write(@table, sql, binds, returned_row:)
  end
end
