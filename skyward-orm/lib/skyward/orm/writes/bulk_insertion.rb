# frozen_string_literal: true

# @rbs generic R
class Skyward::ORM::Writes::BulkInsertion
  # @rbs @table: singleton(Skyward::ORM::Record)
  # @rbs @rows: Array[Hash[Symbol, untyped]]
  # @rbs @session: Skyward::ORM::Connection::Session
  # @rbs @conflict: Skyward::ORM::Statements::Conflict?

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs rows: Array[Hash[Symbol, untyped]]
  # @rbs session: Skyward::ORM::Connection::Session
  # @rbs conflict: Skyward::ORM::Statements::Conflict?
  # @rbs return: void
  def initialize(table, rows, session: Skyward::ORM::Connection::SESSION, conflict: nil)
    @table = table
    @rows = rows
    @session = session
    @conflict = conflict
    freeze
  end

  # @rbs *columns: Symbol
  # @rbs return: Skyward::ORM::Writes::BulkInsertion[R]
  def on_conflict_do_nothing(*columns) = resolving(Skyward::ORM::Statements.do_nothing(@table, columns))

  # @rbs *columns: Symbol
  # @rbs set: Array[Symbol]
  # @rbs return: Skyward::ORM::Writes::BulkInsertion[R]
  def on_conflict_do_update(*columns, set:) = resolving(Skyward::ORM::Statements.do_update(@table, columns, set))

  # @rbs () -> Skyward::ORM::Writes::Returning[Array[R]]
  #    | [S] (Skyward::ORM::_Row[S] row) -> Skyward::ORM::Writes::Returning[Array[S]]
  def returning(row = nil)
    write = modification.returning(row || @table) #: untyped
    Skyward::ORM::Writes::Returning.new(-> { @rows.empty? ? [] : write.run })
  end

  # @rbs return: Integer | Skyward::ORM::Violation
  def run = @rows.empty? ? 0 : modification.run

  # @rbs return: Integer
  def run! = Skyward::ORM::Statements.unviolated(run)

  private

  # @rbs conflict: Skyward::ORM::Statements::Conflict
  # @rbs return: Skyward::ORM::Writes::BulkInsertion[R]
  def resolving(conflict) = Skyward::ORM::Writes::BulkInsertion.new(@table, @rows, session: @session, conflict:)

  # @rbs return: Skyward::ORM::Writes::Modification[R]
  def modification
    statement = lambda do |database, returned_row|
      Skyward::ORM::Statements.insert_all(database, @table, @rows, returned_row, conflict: @conflict)
    end #: Skyward::ORM::Writes::Modification::statement
    Skyward::ORM::Writes::Modification.new(@table, @session, statement)
  end
end
