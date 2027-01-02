# frozen_string_literal: true

# @rbs generic R
class Skyward::ORM::Projection
  include Skyward::ORM::Queries::Clauses #[R]

  # @rbs name: Symbol
  # @rbs return: Skyward::ORM::Queries::Named[R]
  def as(name) = Skyward::ORM::Queries::Named.new(name, plan, session: @session)
end
