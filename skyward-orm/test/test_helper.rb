# frozen_string_literal: true

require 'fileutils'
require 'minitest/autorun'
require 'skyward/orm'
require 'tmpdir'
require 'uri'
require_relative 'assertions'
require_relative '../../tooling/test/support/assert_raises_with_message'
require_relative '../../tooling/test/support/test_order'
require_relative '../../tooling/test/support/test_order_reporter'

module TestDatabase
  extend self

  Skyward::ORM::Adapters::SCHEMES.each_value { |adapter| require adapter.driver }

  class Empty
    attr_reader :url, :adapter

    def initialize(url:, adapter:, location:)
      @url = url
      @adapter = adapter
      @location = location
      freeze
    end

    def connect = adapter.connect(@location)

    def primary_key
      [adapter.sql_type(TestDatabase.column(:integer)), adapter.identity, 'PRIMARY KEY'].compact.join(' ')
    end

    def error(sql)
      connect.execute_batch(sql)
    rescue StandardError => e
      e.message
    end

    def violation(sql, table)
      connection = connect
      connection.execute_batch(sql)
    rescue StandardError => e
      adapter.violation(e, adapter.tables(connection), table)
    end

    def violated(expected, sql, table) = expected.with(message: violation(sql, table)&.message)

    def numbered
      numbering = adapter
      Module.new do
        extend numbering

        def self.placeholder(position) = "$#{position}"
        def self.numbered_placeholders? = true
      end
    end

    def shown(sql, values)
      numbered = sql.gsub('?').with_index(1) { |_, position| adapter.placeholder(position) }
      [numbered, values.map { |value| adapter.encode(value) }]
    end
  end

  class Recording
    def initialize(connection:, sent:)
      @connection = connection
      @sent = sent
      freeze
    end

    def execute(sql, binds = [], prepare: false)
      @sent << [sql, binds]
      @connection.execute(sql, binds, prepare:)
    end

    def execute2(sql, *binds, prepare: false)
      @sent << [sql, binds]
      @connection.execute2(sql, *binds, prepare:)
    end

    def changes = @connection.changes

    def transaction_active? = @connection.transaction_active?
  end

  class Preparing
    def initialize(connection:, prepared:)
      @connection = connection
      @prepared = prepared
      freeze
    end

    def execute(sql, binds = [], prepare: false)
      @prepared << [sql, prepare]
      @connection.execute(sql, binds, prepare:)
    end

    def execute2(sql, *binds, prepare: false)
      @prepared << [sql, prepare]
      @connection.execute2(sql, *binds, prepare:)
    end

    def execute_batch(sql) = @connection.execute_batch(sql)

    def changes = @connection.changes

    def transaction_active? = @connection.transaction_active?
  end

  DIRECTORY = Dir.mktmpdir('skyward-orm-test')
  Minitest.after_run { FileUtils.rm_rf(DIRECTORY) }

  CLOSE_CONNECTIONS_HOLDING_LOCKS_OR_SLOTS = <<~SQL
    SELECT pg_terminate_backend(pid) FROM pg_stat_activity
    WHERE datname = current_database() AND pid <> pg_backend_pid();
  SQL

  EMPTY_PUBLIC_SCHEMA = <<~SQL
    SET client_min_messages = warning;
    DROP SCHEMA IF EXISTS public CASCADE;
    CREATE SCHEMA public;
  SQL

  def source(table, alias_name: nil, definition: nil)
    Skyward::ORM::Queries::Source.new(table:, alias_name:, definition:)
  end

  def column(type, element: nil, nullable: false, union: [])
    Skyward::ORM::Tables::Column.new(name: :value, type:, nullable:, union:, element:)
  end

  def empty(kind = ENV.fetch('TEST_DATABASE', 'sqlite'), second: false)
    url = case kind
          when 'sqlite' then "sqlite://#{File.join(Dir.mktmpdir(nil, DIRECTORY), 'test.db')}"
          when 'postgresql' then reset(second ? beside(postgres_url) : postgres_url)
          else raise ArgumentError, "TEST_DATABASE is sqlite or postgresql, not #{kind.inspect}"
          end
    adapter, location = resolve(url)
    Empty.new(url:, adapter:, location:)
  end

  def database(adapter, tables = nil, &opener)
    pool = Skyward::ORM::Connection::Pool.new(1, opener)
    Skyward::ORM::Database.new(adapter, pool, tables, check: false)
  end

  private

  def postgres_url
    ENV.fetch('TEST_POSTGRES_URL') do
      raise 'Set TEST_POSTGRES_URL to a PostgreSQL database the tests can empty. CONTRIBUTING.md says how.'
    end
  end

  def resolve(url)
    Skyward::ORM::Adapters.resolve(
      url,
      schemes: Skyward::ORM::Adapters::SCHEMES,
      requirer: ->(feature) { require feature }
    )
  end

  def postgresql(url)
    adapter, location = resolve(url)
    adapter.connect(location)
  end

  def beside(url)
    uri = URI(url)
    name = "#{uri.path.delete_prefix('/')}_second"
    connection = postgresql(url)
    if connection.execute('SELECT 1 FROM pg_database WHERE datname = $1', [name]).empty?
      connection.execute_batch("CREATE DATABASE #{Skyward::ORM::Statements.quote(name.to_sym)}")
    end
    uri.path = "/#{name}"
    uri.to_s
  ensure
    connection&.close
  end

  def reset(url)
    connection = postgresql(url)
    connection.execute_batch(CLOSE_CONNECTIONS_HOLDING_LOCKS_OR_SLOTS)
    connection.execute_batch(EMPTY_PUBLIC_SCHEMA)
    url
  ensure
    connection&.close
  end
end

Minitest.register_plugin(TestOrder) if ENV.key?('TEST_ORDER_REPORT')
