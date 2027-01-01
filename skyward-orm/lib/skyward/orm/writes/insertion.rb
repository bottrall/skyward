# frozen_string_literal: true

# @rbs generic R
# @rbs generic Skipped
class Skyward::ORM::Writes::Insertion
  # @rbs @table: singleton(Skyward::ORM::Record)
  # @rbs @values: Hash[Symbol, untyped]
  # @rbs @session: Skyward::ORM::Connection::Session
  # @rbs @conflict: Skyward::ORM::Statements::Conflict?

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs values: Hash[Symbol, untyped]
  # @rbs session: Skyward::ORM::Connection::Session
  # @rbs conflict: Skyward::ORM::Statements::Conflict?
  # @rbs return: void
  def initialize(table, values, session: Skyward::ORM::Connection::SESSION, conflict: nil)
    @table = table
    @values = values
    @session = session
    @conflict = conflict
    freeze
  end

  # @rbs *columns: Symbol
  # @rbs return: Skyward::ORM::Writes::Insertion[R, nil]
  def on_conflict_do_nothing(*columns) = resolving(Skyward::ORM::Statements.do_nothing(@table, columns))

  # @rbs *columns: Symbol
  # @rbs set: Array[Symbol]
  # @rbs return: Skyward::ORM::Writes::Insertion[R, bot]
  def on_conflict_do_update(*columns, set:) = resolving(Skyward::ORM::Statements.do_update(@table, columns, set))

  # @rbs () -> Skyward::ORM::Writes::Returning[R | Skipped]
  #    | [S] (Skyward::ORM::_Row[S] row) -> Skyward::ORM::Writes::Returning[S | Skipped]
  def returning(row = nil)
    write = modification.returning(row || @table)
    Skyward::ORM::Writes::Returning.new(-> { only(write.run) })
  end

  # @rbs return: Integer | Skyward::ORM::Violation
  def run = modification.run

  # @rbs return: Integer
  def run! = Skyward::ORM::Statements.unviolated(run)

  private

  # @rbs conflict: Skyward::ORM::Statements::Conflict
  # @rbs return: Skyward::ORM::Writes::Insertion[R, untyped]
  def resolving(conflict) = Skyward::ORM::Writes::Insertion.new(@table, @values, session: @session, conflict:)

  # @rbs written: Array[untyped] | Skyward::ORM::Violation
  # @rbs return: untyped
  def only(written)
    case written
    when Skyward::ORM::Violation then written
    else @conflict&.set&.empty? ? written.first : written.fetch(0)
    end
  end

  # @rbs return: Skyward::ORM::Writes::Modification[R]
  def modification
    statement = lambda do |database, returned_row|
      Skyward::ORM::Statements.insert(database, @table, @values, returned_row, conflict: @conflict)
    end #: Skyward::ORM::Writes::Modification::statement
    Skyward::ORM::Writes::Modification.new(@table, @session, statement)
  end
end
