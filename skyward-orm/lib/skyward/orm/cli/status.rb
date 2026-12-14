# frozen_string_literal: true

module Skyward::ORM::CLI::Status
  extend self

  # Status only reports, so it can't ask whether a column was renamed, and
  # shows one as a column dropped and another added.
  UNASKED = ->(*) { false } #: ^(Symbol, Symbol, Symbol) -> bool

  # @rbs directory: String
  # @rbs output: _Writer
  # @rbs kernel: singleton(Kernel)
  # @rbs session: Skyward::ORM::Connection::Session
  # @rbs discover: ^() -> Array[singleton(Skyward::ORM::Record)]
  # @rbs generate: ^() -> String?
  # @rbs return: void
  def run(directory:, output:, kernel:, session:, discover:, generate:)
    Skyward::ORM::CLI::BootFile.boot(directory, session, kernel, generate) do |database|
      report(database, directory:, output:, kernel:, discover:)
    end
  end

  private

  # @rbs database: Skyward::ORM::Database
  # @rbs directory: String
  # @rbs output: _Writer
  # @rbs kernel: singleton(Kernel)
  # @rbs discover: ^() -> Array[singleton(Skyward::ORM::Record)]
  # @rbs return: void
  def report(database, directory:, output:, kernel:, discover:)
    status = Skyward::ORM::Migrations::Status
    classes = discover.call
    tables = database.tables
    adapter = database.adapter
    migrations = status.migrations(
      Skyward::ORM::Migrations::Runner.read(File.join(directory, Skyward::ORM::Migrations::Directory::PATH)),
      Skyward::ORM::Migrations::Versions.checksums(database)
    )
    column_types = database.column_types
    changes = Skyward::ORM::Migrations::Diff.changes(classes, column_types, tables, adapter, UNASKED)
    kept = status.kept(classes, column_types, tables)
    unowned = status.unowned(tables, classes)
    output.write(status.text(migrations, changes, kept, unowned, adapter))
    kernel.exit(1) unless status.clean?(migrations, changes, unowned)
  end
end
