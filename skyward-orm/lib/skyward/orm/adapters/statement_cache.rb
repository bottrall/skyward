# frozen_string_literal: true

# @rbs generic S
class Skyward::ORM::Adapters::StatementCache
  LIMIT = 1_000 #: Integer

  MAX_BINDS = 100 #: Integer

  # @rbs @limit: Integer
  # @rbs @statements: Hash[String, S]

  # @rbs limit: Integer
  # @rbs return: void
  def initialize(limit = LIMIT)
    @limit = limit
    @statements = {}
  end

  # @rbs binds: Array[untyped]
  # @rbs return: bool
  def keeps?(binds) = binds.size <= MAX_BINDS

  # @rbs sql: String
  # @rbs return: S?
  def fetch(sql)
    statement = @statements.delete(sql)
    @statements[sql] = statement if statement
  end

  # @rbs sql: String
  # @rbs statement: S
  # @rbs return: S?
  def store(sql, statement)
    @statements[sql] = statement
    return unless @statements.size > @limit

    _sql, evicted = @statements.shift
    evicted
  end

  # @rbs return: Array[S]
  def clear
    cleared = @statements.values
    @statements = {}
    cleared
  end
end
