# frozen_string_literal: true

# @rbs generic R
class Skyward::ORM::Queries::Raw
  # @rbs @row: Class?
  # @rbs @sql: String
  # @rbs @values: Array[untyped]
  # @rbs @session: Skyward::ORM::Connection::Session

  # @rbs row: Skyward::ORM::_Row[untyped] | String
  # @rbs *arguments: untyped
  # @rbs session: Skyward::ORM::Connection::Session
  # @rbs return: Skyward::ORM::Queries::Raw[untyped]
  def self.from(row, *arguments, session: Skyward::ORM::Connection::SESSION)
    case row
    when String then new(nil, row, arguments, session:)
    when Class then new(row, arguments.fetch(0), arguments.drop(1), session:)
    else raise ArgumentError, 'Skyward.query takes a row class or the SQL as its first argument'
    end
  end

  # @rbs row: Class?
  # @rbs sql: String
  # @rbs values: Array[untyped]
  # @rbs session: Skyward::ORM::Connection::Session
  # @rbs return: void
  def initialize(row, sql, values, session:)
    @row = row
    @sql = sql
    @values = values
    @session = session
    freeze
  end

  # @rbs return: Array[R]
  def run
    database = @session.database
    row = @row
    (row ? database.rows(row, @sql, @values) : database.hashes(@sql, @values)) #: Array[untyped]
  end
end
