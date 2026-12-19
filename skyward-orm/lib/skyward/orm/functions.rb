# frozen_string_literal: true

module Skyward::ORM::Functions
  # @rbs url: String
  # @rbs signatures: String
  # @rbs pool: Integer
  # @rbs check: bool
  # @rbs default: bool
  # @rbs instrument: Skyward::ORM::_Instrument?
  # @rbs prepared_statements: bool
  # @rbs return: Skyward::ORM::Database
  def connect(
    url,
    signatures: 'sig',
    pool: 5,
    check: Skyward::ORM::Connection::SESSION.check?,
    default: true,
    instrument: nil,
    prepared_statements: true
  )
    Skyward::ORM::Connection::Instrumented.require_callable(instrument)

    reader = Skyward::Core::Types::Reader.new(Skyward::Core::Signatures.load(signatures), refinements: Skyward::ORM::Tables::ColumnTypes::REFINEMENTS)
    column_types = Skyward::ORM::Tables::ColumnTypes.new(reader)
    adapter, location = Skyward::ORM::Adapters.resolve(
      url,
      schemes: Skyward::ORM::Adapters::SCHEMES,
      requirer: ->(feature) { require(feature) }
    )
    clock_ms = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond) }
    opener = lambda do
      connection = adapter.connect(location)
      if instrument
        Skyward::ORM::Connection::Instrumented.new(connection, instrument, adapter.adapter_name, clock_ms:)
      else
        connection
      end
    end
    connections = Skyward::ORM::Connection::Pool.new(adapter.pool_size(location, pool), opener)
    tables = connections.with { |connection| adapter.tables(connection) }
    database = Skyward::ORM::Database.new(adapter, connections, column_types, tables, check:, prepared_statements:)
    database.check(Skyward::ORM::Tables::Loaded.table_classes(Skyward::ORM::Record)) if check
    default ? Skyward::ORM::Connection::SESSION.connect(database) : database
  end

  # @rbs [T] (Skyward::ORM::Database database) { () -> T } -> T
  def using(database, &)
    given = database #: top
    case given
    when Skyward::ORM::Database
      raise ArgumentError, 'Skyward.using takes a block to run on the database' unless block_given?

      Skyward::ORM::Connection::SESSION.using(given, &)
    else raise ArgumentError, "Skyward.using takes a database Skyward.connect returned, not a #{database.class}"
    end
  end

  # @rbs [T] () { () -> T } -> T
  def transaction(&) = Skyward::ORM::Connection::SESSION.database.transaction(&)

  # @rbs return: bool
  def transaction? = Skyward::ORM::Connection::SESSION.database.transaction?

  # @rbs [T] (Skyward::ORM::_Row[T] row, String sql, *untyped values) -> Array[T]
  #    | (String sql, *untyped values) -> Array[Hash[Symbol, untyped]]
  def query(...) = Skyward::ORM::Connection::SESSION.database.query(...)

  # @rbs directory: String
  # @rbs return: Array[String]
  def migrate(directory)
    database = Skyward::ORM::Connection::SESSION.database
    migrated = database.migrate(Skyward::ORM::Migrations::Runner.read(directory))
    case migrated
    when Array
      database.check(Skyward::ORM::Tables::Loaded.table_classes(Skyward::ORM::Record))
      migrated
    else raise Skyward::ORM::MigrationError, Skyward::ORM::Migrations::Runner.message(migrated)
    end
  end

  # @rbs expression: String
  # @rbs return: Skyward::ORM::Tables::SQL
  def sql(expression)
    given = expression #: top
    case given
    when String then Skyward::ORM::Tables::SQL.new(expression: given.dup.freeze)
    else raise ArgumentError, "Skyward.sql takes the SQL as a String, not #{expression.inspect}"
    end
  end
end
