# frozen_string_literal: true

# @rbs generic Result
class Skyward::ORM::Writes::Returning
  # @rbs @perform: ^() -> (Result | Skyward::ORM::Violation)

  # @rbs perform: ^() -> (Result | Skyward::ORM::Violation)
  # @rbs return: void
  def initialize(perform)
    @perform = perform
    freeze
  end

  # @rbs return: Result | Skyward::ORM::Violation
  def run = @perform.call

  # @rbs return: Result
  def run! = Skyward::ORM::Statements.unviolated(run)
end
