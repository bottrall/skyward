# frozen_string_literal: true

class Skyward::ORM::Record
  extend Skyward::ORM::Tables::Declarations

  # @rbs!
  #   private def initialize_columns: (Hash[Symbol, untyped] columns) -> void
  #   private def load_columns: (*untyped values) -> self
  #   def to_h: () -> Hash[Symbol, untyped]
  #   def deconstruct_keys: (Array[Symbol]? keys) -> Hash[Symbol, untyped]
  #   def inspect: () -> String
  #   def ==: (untyped other) -> bool
  #   def eql?: (untyped other) -> bool
  #   def hash: () -> Integer

  # @dynamic initialize_columns, load_columns, to_h, deconstruct_keys, inspect, ==, eql?, hash
  class_eval(Skyward::ORM::Tables::Rows.source([]), __FILE__, __LINE__)

  # @rbs name: Symbol
  # @rbs return: Skyward::ORM::Expression[untyped]
  def self.[](name) = Skyward::ORM::Statements.column_expression(self, name, nil)

  # @rbs name: Symbol
  # @rbs return: Skyward::ORM::Tables::Alias
  def self.as(name) = Skyward::ORM::Tables::Alias.new(self, name)

  # @rbs return: Skyward::ORM::Query[instance]
  def self.all
    source = Skyward::ORM::Queries::Source.new(table: self, alias_name: nil, definition: nil)
    Skyward::ORM::Query.new(source, Skyward::ORM::Connection::SESSION)
  end

  # @rbs table: Skyward::ORM::Queries::joinable
  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **on: Symbol
  # @rbs return: Skyward::ORM::Query[instance]
  def self.join(table, condition = nil, *values, **on) = all.join(table, condition, *values, **on)

  # @rbs table: Skyward::ORM::Queries::joinable
  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **on: Symbol
  # @rbs return: Skyward::ORM::Query[instance]
  def self.left_join(table, condition = nil, *values, **on) = all.left_join(table, condition, *values, **on)

  # @rbs table: Skyward::ORM::Queries::joinable
  # @rbs return: Skyward::ORM::Query[instance]
  def self.cross_join(table) = all.cross_join(table)

  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **conditions: untyped
  # @rbs return: Skyward::ORM::Query[instance]
  def self.where(condition = nil, *values, **conditions) = all.where(condition, *values, **conditions)

  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **conditions: untyped
  # @rbs return: Skyward::ORM::Query[instance]
  def self.exclude(condition = nil, *values, **conditions) = all.exclude(condition, *values, **conditions)

  # @rbs *columns: Symbol | Skyward::ORM::Expression[untyped] | Skyward::ORM::Queries::Terms::Ordering |
  #              Skyward::ORM::Queries::Clauses[untyped]
  # @rbs **directions: Skyward::ORM::Queries::Terms::direction
  # @rbs return: Skyward::ORM::Query[instance]
  def self.order(*columns, **directions) = all.order(*columns, **directions)

  # @rbs *queries: Skyward::ORM::Queries::Named[untyped]
  # @rbs return: Skyward::ORM::Query[instance]
  def self.with(*queries) = all.with(*queries)

  # @rbs **conditions: untyped
  # @rbs return: instance?
  def self.find_by(**conditions) = all.find_by(**conditions)

  # @rbs [S] (Skyward::ORM::_Row[S] row, **String | Skyward::ORM::Expression[untyped] |
  #    Skyward::ORM::Queries::Clauses[untyped] expressions)
  #    -> Skyward::ORM::Projection[S]
  def self.select(row, **expressions) = all.select(row, **expressions)

  # @rbs **values: untyped
  # @rbs return: Skyward::ORM::Writes::Insertion[instance, bot]
  def self.insert(**values) = Skyward::ORM::Writes::Insertion.new(self, values)

  # @rbs rows: Array[Hash[Symbol, untyped]]
  # @rbs return: Skyward::ORM::Writes::BulkInsertion[instance]
  def self.insert_all(rows) = Skyward::ORM::Writes::BulkInsertion.new(self, rows)

  # @rbs rows: Array[Hash[Symbol, untyped]]
  # @rbs return: Skyward::ORM::Writes::Modification[instance]
  def self.update_each(rows) = all.update_each(rows)

  # @rbs **columns: untyped
  # @rbs return: void
  def initialize(**columns)
    # Ruby warns when initialize is removed, so a table class redefines this method as it gains columns instead:
    # https://bugs.ruby-lang.org/issues/15817
    initialize_columns(columns)
    freeze
  end

  # @rbs **changes: untyped
  # @rbs return: self
  def with(**changes) = self.class.new(**to_h, **changes) #: self
end
