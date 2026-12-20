# frozen_string_literal: true

class Skyward::ORM::Adapters::SQLite::Connection
  # @rbs @database: SQLite3::Database[SQLite3::result_as_array]
  # @rbs @statements: Skyward::ORM::Adapters::StatementCache[SQLite3::Statement]

  # @rbs database: SQLite3::Database[SQLite3::result_as_array]
  # @rbs statements: Skyward::ORM::Adapters::StatementCache[SQLite3::Statement]
  # @rbs return: void
  def initialize(database, statements)
    @database = database
    @statements = statements
  end

  # @rbs sql: String
  # @rbs binds: Array[untyped]
  # @rbs prepare: bool
  # @rbs return: Array[Array[untyped]]
  def execute(sql, binds = [], prepare: false)
    return @database.execute(sql, binds) unless kept?(binds, prepare)

    bound(sql, binds, &:to_a)
  end

  # @rbs sql: String
  # @rbs *binds: untyped
  # @rbs prepare: bool
  # @rbs return: Array[Array[untyped]]
  def execute2(sql, *binds, prepare: false)
    return @database.execute2(sql, *binds) unless kept?(binds, prepare)

    bound(sql, binds) do |statement|
      rows = statement.to_a
      [Array.new(statement.column_count) { |index| statement.column_name(index) }, *rows]
    end
  end

  # @rbs sql: String
  # @rbs return: void
  def execute_batch(sql)
    @database.execute_batch(sql)
  end

  # @rbs return: Integer
  def changes = @database.changes

  # @rbs return: bool
  def transaction_active? = @database.transaction_active?

  # @rbs return: void
  def close
    @statements.clear.each(&:close)
    @database.close
  end

  private

  # @rbs binds: Array[untyped]
  # @rbs prepare: bool
  # @rbs return: bool
  def kept?(binds, prepare) = prepare && @statements.keeps?(binds)

  # @rbs sql: String
  # @rbs binds: Array[untyped]
  # @rbs &: (SQLite3::Statement) -> Array[Array[untyped]]
  # @rbs return: Array[Array[untyped]]
  def bound(sql, binds)
    statement = @statements.fetch(sql) || @database.prepare(sql).tap do |prepared|
      @statements.store(sql, prepared)&.close
    end
    begin
      statement.bind_params(binds)
      yield statement
    ensure
      statement.reset!
    end
  end
end
