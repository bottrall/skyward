# frozen_string_literal: true

module Skyward::ORM::Tables::Columns
  extend self

  COLUMN_TYPES = 'A column is a type such as :string, an enum or a list of one of them, any of them nullable.' #: String

  ELEMENTS = %i[integer float decimal string boolean date time].freeze #: Array[Skyward::Core::Types::scalar]

  UNIONS = %i[enum string_enum integer_enum].freeze #: Array[Skyward::ORM::Tables::column_type]

  # @rbs row: Class
  # @rbs return: Array[Symbol]
  def names(row) = fields(row).map(&:name)

  # @rbs row: Class
  # @rbs return: Array[Skyward::ORM::Tables::Column]
  def of(row)
    fields(row).map { |field| read(field) }
  rescue Skyward::Core::Types::Invalid => e
    raise ArgumentError, "#{row}: #{e.message}"
  end

  # @rbs field: Skyward::Core::Types::Field
  # @rbs return: Skyward::ORM::Tables::Column
  def read(field)
    type = Skyward::Core::Types.present(field.type)
    nullable = field.type.is_a?(Skyward::Core::Types::Nullable)
    case type
    when Skyward::Core::Types::Scalar then column(field, type.name, nullable)
    when Skyward::Core::Types::Enum then column(field, union(type), nullable, union: type.values)
    when Skyward::Core::Types::ArrayOf then list(field, type.type, nullable)
    else refuse(field)
    end
  end

  # @rbs schema: Skyward::ORM::Tables::Schema
  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs return: bool
  def optional?(schema, column)
    column.nullable || column.type == :untyped || column.name == schema.primary_key || schema.defaults.key?(column.name)
  end

  private

  # @rbs row: Class
  # @rbs return: Array[Skyward::Core::Types::Field]
  def fields(row)
    given = row #: untyped
    return given.fields if given.is_a?(Skyward::Core::Types::Shape)

    raise ArgumentError, "#{row.inspect} isn't a row class. Use a table class or a Skyward.data class"
  end

  # @rbs field: Skyward::Core::Types::Field
  # @rbs item: Skyward::Core::Types::t
  # @rbs nullable: bool
  # @rbs return: Skyward::ORM::Tables::Column
  def list(field, item, nullable)
    case item
    when Skyward::Core::Types::Enum
      column(field, :array, nullable, union: item.values, element: union(item))
    when Skyward::Core::Types::Scalar
      return refuse(field) unless ELEMENTS.include?(item.name)

      column(field, :array, nullable, element: item.name)
    else refuse(field)
    end
  end

  # @rbs field: Skyward::Core::Types::Field
  # @rbs type: Skyward::ORM::Tables::column_type
  # @rbs nullable: bool
  # @rbs union: Array[Symbol | String | Integer]
  # @rbs element: Skyward::ORM::Tables::column_type?
  # @rbs return: Skyward::ORM::Tables::Column
  def column(field, type, nullable, union: [], element: nil)
    Skyward::ORM::Tables::Column.new(name: field.name, type:, nullable:, union:, element:)
  end

  # @rbs enum: Skyward::Core::Types::Enum
  # @rbs return: :enum | :string_enum | :integer_enum
  def union(enum)
    case enum.values.fetch(0)
    when Symbol then :enum
    when String then :string_enum
    else :integer_enum
    end
  end

  # @rbs field: Skyward::Core::Types::Field
  # @rbs return: bot
  def refuse(field)
    raise Skyward::Core::Types::Invalid,
          "#{field.name} is #{Skyward::Core::Types.written(field.type)}, which isn't a column type. " \
          "#{COLUMN_TYPES}"
  end
end
