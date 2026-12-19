# frozen_string_literal: true

module Skyward::ORM::CLI::Migrate
  extend self

  NOTHING = "No pending migrations.\n" #: String

  # @rbs directory: String
  # @rbs output: _Writer
  # @rbs kernel: singleton(Kernel)
  # @rbs session: Skyward::ORM::Connection::Session
  # @rbs discover: ^() -> Array[singleton(Skyward::ORM::Record)]
  # @rbs generate: ^() -> String?
  # @rbs return: void
  def run(directory:, output:, kernel:, session:, discover:, generate:)
    Skyward::ORM::CLI::BootFile.boot(directory, session, kernel, generate) do |database|
      migrate(database, directory:, output:, kernel:, discover:)
    end
  end

  private

  # @rbs database: Skyward::ORM::Database
  # @rbs directory: String
  # @rbs output: _Writer
  # @rbs kernel: singleton(Kernel)
  # @rbs discover: ^() -> Array[singleton(Skyward::ORM::Record)]
  # @rbs return: void
  def migrate(database, directory:, output:, kernel:, discover:)
    runner = Skyward::ORM::Migrations::Runner
    migrated = database.migrate(runner.read(File.join(directory, Skyward::ORM::Migrations::Directory::PATH)))
    case migrated
    when Array
      output.write(migrated.empty? ? NOTHING : migrated.map { |version| "Migrated #{version}\n" }.join)
      database.check(discover.call)
    else kernel.abort(runner.message(migrated))
    end
  end
end
