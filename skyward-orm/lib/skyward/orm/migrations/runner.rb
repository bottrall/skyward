# frozen_string_literal: true

require 'digest'

module Skyward::ORM::Migrations::Runner
  extend self

  # @rbs!
  #   type outcome = Array[String] | Edited | Locked | Failed
  #   type unrolled = :nothing | Missing | Irreversible | Raced | Locked | Failed
  #   type rolled_back = String | unrolled

  TABLE = Skyward::ORM::Migrations::Versions::TABLE #: Symbol

  DOWN = /^[ \t]*-- down[ \t]*$/ #: Regexp

  RAN_AT = Skyward::ORM::Tables::Column.new(
    name: :ran_at, type: :time, nullable: false, symbols: [], element: nil
  ) #: Skyward::ORM::Tables::Column

  # @rbs path: String
  # @rbs return: Array[Migration]
  def read(path)
    Skyward::ORM::Migrations::Directory.sql_files(path).map do |file|
      parse(file, File.read(File.join(path, file)))
    end
  end

  # @rbs file: String
  # @rbs source: String
  # @rbs return: Migration
  def parse(file, source)
    up, _, down = source.gsub("\r\n", "\n").partition(DOWN)
    Migration.new(
      file:,
      version: Skyward::ORM::Migrations::Directory.version(file),
      up:,
      down:,
      checksum: Digest::SHA256.hexdigest(up)
    )
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs connection: Skyward::ORM::_Connection
  # @rbs migrations: Array[Migration]
  # @rbs return: outcome
  def run(adapter, connection, migrations)
    # SQLite's COMMIT can fail while another connection is reading, so a table that exists isn't left to IF NOT EXISTS:
    # https://www.sqlite.org/lang_transaction.html#implicit_versus_explicit_transactions
    refused = create_table(adapter, connection) unless versioned?(adapter, connection)
    if refused
      return migrations.empty? ? [] : Locked.new(file: migrations.fetch(0).file, message: refused)
    end

    ran = connection.execute("SELECT version, checksum FROM #{TABLE}").to_h
    changed = migrations.reject { |migration| ran.fetch(migration.version, migration.checksum) == migration.checksum }
    return Edited.new(files: changed.map(&:file)) unless changed.empty?

    none = [] #: Array[String]
    migrations.reject { |migration| ran.key?(migration.version) }.reduce(none) do |versions, migration|
      applied = apply(adapter, connection, migration) do
        pending?(adapter, connection, migration) && change(adapter, connection, migration, migration.up) do
          connection.execute(
            "INSERT INTO #{TABLE} (version, checksum) VALUES (#{adapter.placeholder(1)}, #{adapter.placeholder(2)})",
            [migration.version, migration.checksum]
          )
        end
      end
      case applied
      when Locked, Failed then return applied
      when true then [*versions, migration.version]
      else versions
      end
    end
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs connection: Skyward::ORM::_Connection
  # @rbs migrations: Array[Migration]
  # @rbs return: rolled_back
  def rollback(adapter, connection, migrations)
    version = latest(connection) if versioned?(adapter, connection)
    return :nothing unless version

    migration = migrations.find { |candidate| candidate.version == version }
    return Missing.new(version:) unless migration
    return Irreversible.new(file: migration.file) if migration.down.strip.empty?

    undone = apply(adapter, connection, migration) do
      latest(connection) == version && change(adapter, connection, migration, migration.down) do
        connection.execute("DELETE FROM #{TABLE} WHERE version = #{adapter.placeholder(1)}", [version])
      end
    end
    case undone
    when Locked, Failed then undone
    when true then version
    else Raced.new(file: migration.file)
    end
  end

  # @rbs database: Skyward::ORM::Database
  # @rbs migrations: Array[Migration]
  # @rbs tables: Array[singleton(Skyward::ORM::Record)]
  # @rbs return: Array[String]
  def migrate(database, migrations, tables)
    migrated = database.migrate(migrations)
    case migrated
    when Array
      database.check(tables)
      migrated
    else raise Skyward::ORM::MigrationError, message(migrated)
    end
  end

  # @rbs failure: Edited | Locked | Failed
  # @rbs return: String
  def message(failure)
    case failure
    when Edited
      files = failure.files.map { |file| "  #{file}\n" }.join
      "These migrations changed after they ran, so none ran:\n#{files}" \
        'Put each back as it was, and make the change in a new migration. Only a -- down section can change.'
    when Locked
      "#{failure.file} couldn't take the migration lock, which another migrator may hold, so neither it nor any " \
      "later migration ran: #{failure.message}"
    else "#{failure.file} failed, so it was rolled back and no later migration ran: #{failure.message}"
    end
  end

  # @rbs failure: unrolled
  # @rbs return: String
  def rollback_message(failure)
    case failure
    when :nothing then "No migration has run, so there's nothing to roll back."
    when Missing
      "#{failure.version} is the latest migration to have run, but its file is gone, so it can't be rolled back. " \
      'Put its file back to roll it back.'
    when Irreversible
      "#{failure.file} has nothing in its -- down section, so it wasn't rolled back. " \
      'Write the SQL that undoes it there.'
    when Raced
      "#{failure.file} isn't the latest migration anymore, since another migrator ran or rolled back one while " \
      "this one waited for the lock, so it wasn't rolled back."
    when Locked
      "#{failure.file} couldn't take the migration lock, which another migrator may hold, so it wasn't rolled back: " \
      "#{failure.message}"
    else "Rolling back #{failure.file} failed, so its -- down section was undone and it still counts as run: " \
         "#{failure.message}"
    end
  end

  private

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs connection: Skyward::ORM::_Connection
  # @rbs return: bool
  def versioned?(adapter, connection) = adapter.tables(connection).any? { |table| table.name == TABLE }

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs connection: Skyward::ORM::_Connection
  # @rbs return: String?
  def create_table(adapter, connection)
    # Even with IF NOT EXISTS, two migrators that start together can collide in PostgreSQL's catalog without the lock:
    # https://www.postgresql.org/message-id/CA%2BTgmoZAdYVtwBfp1FL2sMZbiHCWT4UPrzRLNnX1Nb30Ku3-gg%40mail.gmail.com
    connection.execute_batch(adapter.begin_migration)
  rescue StandardError => e
    cancel(connection)
    e.message
  else
    settled = false
    begin
      connection.execute(
        "CREATE TABLE IF NOT EXISTS #{TABLE} (version TEXT PRIMARY KEY, checksum TEXT NOT NULL, " \
        "ran_at #{adapter.sql_type(RAN_AT)} NOT NULL DEFAULT CURRENT_TIMESTAMP)"
      )
      connection.execute('COMMIT')
      settled = true
    ensure
      cancel(connection) unless settled
    end
    nil
  ensure
    end_migration(adapter, connection)
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs connection: Skyward::ORM::_Connection
  # @rbs migration: Migration
  # @rbs &: () -> (bool | Failed)
  # @rbs return: bool | Locked | Failed
  def apply(adapter, connection, migration, &)
    connection.execute_batch(adapter.begin_migration)
  rescue StandardError => e
    cancel(connection)
    Locked.new(file: migration.file, message: e.message)
  else
    run_locked(connection, migration, &)
  ensure
    end_migration(adapter, connection)
  end

  # @rbs connection: Skyward::ORM::_Connection
  # @rbs migration: Migration
  # @rbs &: () -> (bool | Failed)
  # @rbs return: bool | Failed
  def run_locked(connection, migration)
    settled = false
    begin
      applied = yield
      connection.execute(applied.is_a?(Failed) ? 'ROLLBACK' : 'COMMIT')
      settled = true
      applied
    rescue StandardError => e
      Failed.new(file: migration.file, message: e.message)
    ensure
      cancel(connection) unless settled
    end
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs connection: Skyward::ORM::_Connection
  # @rbs return: void
  def end_migration(adapter, connection)
    sql = adapter.end_migration
    connection.execute_batch(sql) if sql
  end

  # @rbs connection: Skyward::ORM::_Connection
  # @rbs return: void
  def cancel(connection)
    connection.execute('ROLLBACK')
  rescue StandardError
    # SQLite ends the transaction itself on some errors, and then ROLLBACK raises:
    # https://www.sqlite.org/lang_transaction.html#response_to_errors_within_a_transaction
    nil
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs connection: Skyward::ORM::_Connection
  # @rbs migration: Migration
  # @rbs return: bool
  def pending?(adapter, connection, migration)
    connection.execute("SELECT 1 FROM #{TABLE} WHERE version = #{adapter.placeholder(1)}", [migration.version]).empty?
  end

  # @rbs connection: Skyward::ORM::_Connection
  # @rbs return: String?
  def latest(connection) = connection.execute("SELECT max(version) FROM #{TABLE}").dig(0, 0)

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs connection: Skyward::ORM::_Connection
  # @rbs migration: Migration
  # @rbs section: String
  # @rbs &: () -> void
  # @rbs return: true | Failed
  def change(adapter, connection, migration, section)
    connection.execute_batch(section)
    violations = adapter.foreign_key_violations(connection)
    if violations.any?
      return Failed.new(file: migration.file, message: "foreign key check failed: #{violations.join(', ')}")
    end

    yield
    true
  end
end
