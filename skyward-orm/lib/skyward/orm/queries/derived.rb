# frozen_string_literal: true

class Skyward::ORM::Queries::Derived
  # @dynamic table_name, row, schema
  attr_reader :table_name #: Symbol
  attr_reader :row #: Class
  attr_reader :schema #: Skyward::ORM::Tables::Schema

  # @rbs table_name: Symbol
  # @rbs row: Class
  # @rbs return: void
  def initialize(table_name, row)
    @table_name = table_name
    @row = row
    columns = Skyward::ORM::Tables::Columns.of(row).to_h { |column| [column.name, column] }.freeze
    @schema = Skyward::ORM::Tables::Declarations::EMPTY.with(table: table_name, columns:)
    freeze
  end

  # @rbs return: String
  def to_s = "Query #{@table_name.inspect}"

  # @rbs other: untyped
  # @rbs return: bool
  def ==(other) = other.is_a?(Skyward::ORM::Queries::Derived) && other.table_name == @table_name && other.row == @row

  # @rbs other: untyped
  # @rbs return: bool
  def eql?(other) = self == other

  # @rbs return: Integer
  def hash = [self.class, @table_name, @row].hash
end
