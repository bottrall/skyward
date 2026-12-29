# frozen_string_literal: true

class Skyward::ORM::Adapters::PostgreSQL::Connection
  RESULT_CHANGED_SOURCE_FUNCTION = 'RevalidateCachedQuery' #: String

  # @rbs @connection: PG::Connection
  # @rbs @statements: Skyward::ORM::Adapters::StatementCache[String]
  # @rbs @prepared: Integer
  # @rbs @changes: Integer

  # @rbs connection: PG::Connection
  # @rbs statements: Skyward::ORM::Adapters::StatementCache[String]
  # @rbs return: void
  def initialize(connection, statements)
    @connection = connection
    @statements = statements
    @prepared = 0
    @changes = 0
  end

  # @rbs sql: String
  # @rbs binds: Array[untyped]
  # @rbs prepare: bool
  # @rbs return: Array[Array[String?]]
  def execute(sql, binds = [], prepare: false)
    run(sql, binds, prepare) do |result|
      @changes = result.cmd_tuples
      result.values
    end
  end

  # @dynamic changes
  attr_reader :changes #: Integer

  # @rbs sql: String
  # @rbs *binds: untyped
  # @rbs prepare: bool
  # @rbs return: Array[Array[String?]]
  def execute2(sql, *binds, prepare: false)
    run(sql, binds, prepare) do |result|
      columns = result.fields #: Array[String]
      [columns, *result.values]
    end
  end

  # @rbs sql: String
  # @rbs return: void
  def execute_batch(sql)
    @connection.exec(sql).clear
  end

  # @rbs return: bool
  def transaction_active? = @connection.transaction_status != PG::PQTRANS_IDLE

  # @rbs return: void
  def close
    @connection.close
  end

  private

  # @rbs [T] (String sql, Array[untyped] binds, bool prepare) { (PG::Result result) -> T } -> T
  def run(sql, binds, prepare, &)
    return @connection.exec_params(sql, binds, &) unless prepare && @statements.keeps?(binds)

    name = @statements.fetch(sql) || keep(sql)
    begin
      @connection.exec_prepared(name, binds, &)
    rescue PG::InvalidSqlStatementName, PG::FeatureNotSupported => e
      raise unless stale?(e)

      @statements.clear
      raise if transaction_active?

      @connection.exec('DEALLOCATE ALL').clear
      @connection.exec_prepared(keep(sql), binds, &)
    end
  end

  # @rbs sql: String
  # @rbs return: String
  def keep(sql)
    name = "skyward_#{@prepared += 1}"
    @connection.prepare(name, sql).clear
    evicted = @statements.store(sql, name)
    # Unlike DEALLOCATE, the protocol's Close succeeds on a statement DISCARD ALL has already dropped:
    # https://www.postgresql.org/docs/current/protocol-flow.html#PROTOCOL-FLOW-EXT-QUERY
    @connection.close_prepared(evicted).clear if evicted
    name
  end

  # @rbs error: PG::Error
  # @rbs return: bool
  def stale?(error)
    return true if error.is_a?(PG::InvalidSqlStatementName)

    # PostgreSQL reports a changed result as 0A000, which it uses for unrelated errors too:
    # https://www.postgresql.org/message-id/CAKFQuwYMDbB9FJJAACDKoxzeNqtL5wAz%3D9Oiz3qQ604GtC7Q7A%40mail.gmail.com
    result = error.result #: PG::Result
    result.error_field(PG::PG_DIAG_SOURCE_FUNCTION) == RESULT_CHANGED_SOURCE_FUNCTION
  end
end
