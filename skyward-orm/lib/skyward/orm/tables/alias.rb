# frozen_string_literal: true

class Skyward::ORM::Tables::Alias
  # @dynamic table, name
  attr_reader :table #: singleton(Skyward::ORM::Record)
  attr_reader :name #: Symbol

  # @rbs @session: Skyward::ORM::Connection::Session

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs name: untyped
  # @rbs session: Skyward::ORM::Connection::Session
  # @rbs return: void
  def initialize(table, name, session: Skyward::ORM::Connection::SESSION)
    raise ArgumentError, "A table alias must be a Symbol, such as :t, not #{name.inspect}" unless name.is_a?(Symbol)

    @table = table
    @name = name
    @session = session
    freeze
  end

  # @rbs return: String
  def inspect = Skyward::ORM::Statements.described(@table, @name)

  # @rbs column: Symbol
  # @rbs return: Skyward::ORM::Expression[untyped]
  def [](column) = Skyward::ORM::Statements.column_expression(@table, column, @name)

  # @rbs return: Skyward::ORM::Query[untyped]
  def all = Skyward::ORM::Query.new(@table, @session, alias_name: @name)

  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **conditions: untyped
  # @rbs return: Skyward::ORM::Query[untyped]
  def where(condition = nil, *values, **conditions) = all.where(condition, *values, **conditions)

  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **conditions: untyped
  # @rbs return: Skyward::ORM::Query[untyped]
  def exclude(condition = nil, *values, **conditions) = all.exclude(condition, *values, **conditions)

  # @rbs table: singleton(Skyward::ORM::Record) | Skyward::ORM::Tables::Alias
  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **on: Symbol
  # @rbs return: Skyward::ORM::Query[untyped]
  def join(table, condition = nil, *values, **on) = all.join(table, condition, *values, **on)

  # @rbs table: singleton(Skyward::ORM::Record) | Skyward::ORM::Tables::Alias
  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **on: Symbol
  # @rbs return: Skyward::ORM::Query[untyped]
  def left_join(table, condition = nil, *values, **on) = all.left_join(table, condition, *values, **on)

  # @rbs table: singleton(Skyward::ORM::Record) | Skyward::ORM::Tables::Alias
  # @rbs return: Skyward::ORM::Query[untyped]
  def cross_join(table) = all.cross_join(table)

  # @rbs *columns: Symbol | Skyward::ORM::Expression[untyped] | Skyward::ORM::Queries::Terms::Ordering |
  #              Skyward::ORM::Queries::Clauses[untyped]
  # @rbs **directions: Skyward::ORM::Queries::Terms::direction
  # @rbs return: Skyward::ORM::Query[untyped]
  def order(*columns, **directions) = all.order(*columns, **directions)

  # @rbs [S] (Skyward::ORM::_Row[S] row, **String | Skyward::ORM::Expression[untyped] |
  #    Skyward::ORM::Queries::Clauses[untyped] expressions)
  #    -> Skyward::ORM::Projection[S]
  def select(row, **expressions) = all.select(row, **expressions)

  # @rbs **conditions: untyped
  # @rbs return: untyped
  def find_by(**conditions) = all.find_by(**conditions)
end
