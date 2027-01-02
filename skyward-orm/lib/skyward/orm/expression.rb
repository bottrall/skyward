# frozen_string_literal: true

# @rbs generic T
class Skyward::ORM::Expression
  # @dynamic term
  attr_reader :term #: Skyward::ORM::Queries::Terms::term

  # @rbs term: Skyward::ORM::Queries::Terms::term
  # @rbs return: void
  def initialize(term)
    @term = term
    freeze
  end

  # @rbs other: T | Skyward::ORM::Expression[untyped] | Skyward::ORM::Queries::Clauses[untyped]
  # @rbs return: Skyward::ORM::Expression[bool]
  def lt(other) = compare('<', other)

  # @rbs other: T | Skyward::ORM::Expression[untyped] | Skyward::ORM::Queries::Clauses[untyped]
  # @rbs return: Skyward::ORM::Expression[bool]
  def lte(other) = compare('<=', other)

  # @rbs other: T | Skyward::ORM::Expression[untyped] | Skyward::ORM::Queries::Clauses[untyped]
  # @rbs return: Skyward::ORM::Expression[bool]
  def gt(other) = compare('>', other)

  # @rbs other: T | Skyward::ORM::Expression[untyped] | Skyward::ORM::Queries::Clauses[untyped]
  # @rbs return: Skyward::ORM::Expression[bool]
  def gte(other) = compare('>=', other)

  # @rbs value: T? | Array[T?] | Range[T?] | Skyward::ORM::Expression[untyped] |
  #             Skyward::ORM::Queries::Clauses[untyped]
  # @rbs return: Skyward::ORM::Expression[bool]
  def eq(value) = all(Skyward::ORM::Queries::Terms.equal(@term, value))

  # @rbs other: Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped]
  # @rbs return: Skyward::ORM::Expression[bool]
  def and(other) = all(conditions + other.conditions)

  # @rbs other: Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped]
  # @rbs return: Skyward::ORM::Expression[bool]
  def or(other)
    Skyward::ORM::Expression.new(
      Skyward::ORM::Queries::Terms::Disjunction.new(left: conditions, right: other.conditions)
    )
  end

  # @rbs return: Skyward::ORM::Expression[bool]
  def not = Skyward::ORM::Expression.new(Skyward::ORM::Queries::Terms::Negation.new(conditions:))

  # @rbs return: Skyward::ORM::Expression[Integer]
  def count = aggregate(:count)

  # @rbs return: Skyward::ORM::Expression[T | BigDecimal]
  def sum = aggregate(:sum)

  # @rbs return: Skyward::ORM::Expression[T]
  def min = aggregate(:min)

  # @rbs return: Skyward::ORM::Expression[T]
  def max = aggregate(:max)

  # @rbs return: Skyward::ORM::Queries::Terms::Ordering
  def desc = Skyward::ORM::Queries::Terms::Ordering.new(term: @term, direction: :desc)

  # @rbs return: Array[Skyward::ORM::Queries::Terms::term]
  def conditions = Skyward::ORM::Queries::Terms.conditions(@term)

  private

  # @rbs function: Symbol
  # @rbs return: Skyward::ORM::Expression[untyped]
  def aggregate(function)
    Skyward::ORM::Expression.new(Skyward::ORM::Queries::Terms.aggregate(function, @term))
  end

  # @rbs operator: String
  # @rbs other: untyped
  # @rbs return: Skyward::ORM::Expression[bool]
  def compare(operator, other)
    Skyward::ORM::Expression.new(Skyward::ORM::Queries::Terms.compare(@term, operator, other))
  end

  # @rbs conditions: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs return: Skyward::ORM::Expression[bool]
  def all(conditions)
    Skyward::ORM::Expression.new(
      conditions.one? ? conditions.fetch(0) : Skyward::ORM::Queries::Terms::Conjunction.new(conditions:)
    )
  end
end
