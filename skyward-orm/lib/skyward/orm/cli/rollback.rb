# frozen_string_literal: true

module Skyward::ORM::CLI::Rollback
  extend self

  # @rbs directory: String
  # @rbs output: _Writer
  # @rbs kernel: singleton(Kernel)
  # @rbs session: Skyward::ORM::Connection::Session
  # @rbs generate: ^() -> String?
  # @rbs return: void
  def run(directory:, output:, kernel:, session:, generate:)
    Skyward::ORM::CLI::BootFile.boot(directory, session, kernel, generate) do |database|
      runner = Skyward::ORM::Migrations::Runner
      rolled_back = database.rollback(runner.read(File.join(directory, Skyward::ORM::Migrations::Directory::PATH)))
      case rolled_back
      when String then output.write("Rolled back #{rolled_back}\n")
      else kernel.abort(runner.rollback_message(rolled_back))
      end
    end
  end
end
