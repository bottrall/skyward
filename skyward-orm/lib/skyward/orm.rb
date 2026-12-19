# frozen_string_literal: true

require 'bigdecimal'
require 'date'
require 'json'
require 'skyward/core'
require 'zeitwerk'
require_relative 'orm/version'

loader = Zeitwerk::Loader.for_gem_extension(Skyward)
loader.inflector.inflect(
  'orm' => 'ORM', 'sql' => 'SQL', 'sqlite' => 'SQLite', 'postgresql' => 'PostgreSQL', 'cli' => 'CLI'
)
loader.ignore("#{__dir__}/orm/commands.rb")
loader.setup

dir = __dir__ #: String
Skyward::Core::Signatures.register(File.expand_path('../../sig', dir))

module Skyward
  # @rbs url: String
  # @rbs signatures: String
  # @rbs pool: Integer
  # @rbs check: bool
  # @rbs default: bool
  # @rbs instrument: ORM::_Instrument?
  # @rbs prepared_statements: bool
  # @rbs return: ORM::Database
  def self.connect(
    url,
    signatures: 'sig',
    pool: 5,
    check: ORM::Connection::SESSION.check?,
    default: true,
    instrument: nil,
    prepared_statements: true
  )
    ORM::Connection::Instrumented.require_callable(instrument)

    reader = Core::Types::Reader.new(Core::Signatures.load(signatures), refinements: ORM::Tables::ColumnTypes::REFINEMENTS)
    column_types = ORM::Tables::ColumnTypes.new(reader)
    adapter, location = ORM::Adapters.resolve(
      url,
      schemes: ORM::Adapters::SCHEMES,
      requirer: ->(feature) { require(feature) }
    )
    clock_ms = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond) }
    opener = lambda do
      connection = adapter.connect(location)
      if instrument
        ORM::Connection::Instrumented.new(connection, instrument, adapter.adapter_name, clock_ms:)
      else
        connection
      end
    end
    connections = ORM::Connection::Pool.new(adapter.pool_size(location, pool), opener)
    tables = connections.with { |connection| adapter.tables(connection) }
    database = ORM::Database.new(adapter, connections, column_types, tables, check:, prepared_statements:)
    database.check(ORM::Tables::Loaded.table_classes(ORM::Record)) if check
    default ? ORM::Connection::SESSION.connect(database) : database
  end

  # @rbs [T] (ORM::Database database) { () -> T } -> T
  def self.using(database, &)
    given = database #: top
    case given
    when ORM::Database
      raise ArgumentError, 'Skyward.using takes a block to run on the database' unless block_given?

      ORM::Connection::SESSION.using(given, &)
    else raise ArgumentError, "Skyward.using takes a database Skyward.connect returned, not a #{database.class}"
    end
  end

  # @rbs [T] () { () -> T } -> T
  def self.transaction(&) = ORM::Connection::SESSION.database.transaction(&)

  # @rbs return: bool
  def self.transaction? = ORM::Connection::SESSION.database.transaction?

  # @rbs [T] (ORM::_Row[T] row, String sql, *untyped values) -> Array[T]
  #    | (String sql, *untyped values) -> Array[Hash[Symbol, untyped]]
  def self.query(...) = ORM::Connection::SESSION.database.query(...)

  # @rbs directory: String
  # @rbs return: Array[String]
  def self.migrate(directory)
    database = ORM::Connection::SESSION.database
    migrated = database.migrate(ORM::Migrations::Runner.read(directory))
    case migrated
    when Array
      database.check(ORM::Tables::Loaded.table_classes(ORM::Record))
      migrated
    else raise ORM::MigrationError, ORM::Migrations::Runner.message(migrated)
    end
  end

  # @rbs expression: String
  # @rbs return: ORM::Tables::SQL
  def self.sql(expression)
    given = expression #: top
    case given
    when String then ORM::Tables::SQL.new(expression: given.dup.freeze)
    else raise ArgumentError, "Skyward.sql takes the SQL as a String, not #{expression.inspect}"
    end
  end
end
