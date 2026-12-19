# frozen_string_literal: true

module Skyward::ORM::Database::Decoders
  extend self

  # @rbs row: Class
  # @rbs columns: Array[Skyward::ORM::Tables::Column]
  # @rbs positions: Array[Integer]
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: ^(Array[untyped]) -> untyped
  def compile(row, columns, positions, adapter)
    row.instance_eval(source(row, columns, positions, adapter), __FILE__, __LINE__)
  end

  private

  # @rbs row: Class
  # @rbs columns: Array[Skyward::ORM::Tables::Column]
  # @rbs positions: Array[Integer]
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: String
  def source(row, columns, positions, adapter)
    values = columns.map.with_index do |column, index|
      value = "value#{index}"
      "(#{value} = values[#{positions.fetch(index)}]).nil? ? nil : #{adapter.decoding(column, value)}"
    end
    "# frozen_string_literal: true\n->(values) { #{construction(row, columns, values)} }"
  end

  # @rbs row: Class
  # @rbs columns: Array[Skyward::ORM::Tables::Column]
  # @rbs values: Array[String]
  # @rbs return: String
  def construction(row, columns, values)
    if row.instance_method(:initialize).owner == Skyward::ORM::Record
      "allocate.__send__(:load_columns, #{values.join(', ')})"
    else
      "new(#{columns.zip(values).map { |column, value| "#{column.name.name.inspect}: #{value}" }.join(', ')})"
    end
  end
end
