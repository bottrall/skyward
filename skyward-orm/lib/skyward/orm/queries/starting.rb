# frozen_string_literal: true

# @rbs generic R
module Skyward::ORM::Queries::Starting
  # @rbs!
  #   def all: () -> Skyward::ORM::Query[R]

  # @dynamic all

  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **conditions: untyped
  # @rbs return: Skyward::ORM::Query[R]
  def where(condition = nil, *values, **conditions) = all.where(condition, *values, **conditions)

  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **conditions: untyped
  # @rbs return: Skyward::ORM::Query[R]
  def exclude(condition = nil, *values, **conditions) = all.exclude(condition, *values, **conditions)

  # @rbs table: Skyward::ORM::Queries::joinable
  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **on: Symbol
  # @rbs return: Skyward::ORM::Query[R]
  def join(table, condition = nil, *values, **on) = all.join(table, condition, *values, **on)

  # @rbs table: Skyward::ORM::Queries::joinable
  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **on: Symbol
  # @rbs return: Skyward::ORM::Query[R]
  def left_join(table, condition = nil, *values, **on) = all.left_join(table, condition, *values, **on)

  # @rbs table: Skyward::ORM::Queries::joinable
  # @rbs return: Skyward::ORM::Query[R]
  def cross_join(table) = all.cross_join(table)

  # @rbs *columns: Symbol | Skyward::ORM::Expression[untyped] | Skyward::ORM::Queries::Terms::Ordering |
  #              Skyward::ORM::Queries::Clauses[untyped]
  # @rbs **directions: Skyward::ORM::Queries::Terms::direction
  # @rbs return: Skyward::ORM::Query[R]
  def order(*columns, **directions) = all.order(*columns, **directions)

  # @rbs *queries: Skyward::ORM::Queries::Named[untyped]
  # @rbs return: Skyward::ORM::Query[R]
  def with(*queries) = all.with(*queries)

  # @rbs [S] (Skyward::ORM::_Row[S] row, **String | Skyward::ORM::Expression[untyped] |
  #    Skyward::ORM::Queries::Clauses[untyped] expressions)
  #    -> Skyward::ORM::Projection[S]
  def select(row, **expressions) = all.select(row, **expressions)

  # @rbs **conditions: untyped
  # @rbs return: R?
  def find_by(**conditions) = all.find_by(**conditions)
end
