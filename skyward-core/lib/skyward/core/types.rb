# frozen_string_literal: true

require 'bigdecimal'
require 'date'

module Skyward::Core::Types
  extend self

  # @rbs!
  #   type scalar = :string | :integer | :float | :decimal | :boolean | :date | :time | :uuid | :bytes | :int32 | :int16
  #     | :json | :untyped
  #   type t = Scalar | Enum | Nullable | ArrayOf | Named | Partial | Union
  #   type spec = scalar | t | Class | Array[spec]

  Scalar = Data.define(
    :name #: scalar
  )

  Enum = Data.define(
    :values #: Array[Symbol | String | Integer]
  )

  Nullable = Data.define(
    :type #: t
  )

  ArrayOf = Data.define(
    :type #: t
  )

  Named = Data.define(
    :klass #: Class & Shape
  )

  Partial = Data.define(
    :klass #: Class & Shape
  )

  Union = Data.define(
    :types #: Array[t]
  )

  Field = Data.define(
    :name, #: Symbol
    :type, #: t
    :description, #: String?
    :default, #: untyped
    :length, #: Range[Integer?]?
    :range, #: Range[Integer?]?
    :example #: untyped
  )

  CLASSES = {
    string: 'String',
    integer: 'Integer',
    float: 'Float',
    decimal: 'BigDecimal',
    boolean: 'bool',
    date: 'Date',
    time: 'Time',
    uuid: 'String',
    bytes: 'String',
    int32: 'Integer',
    int16: 'Integer',
    json: 'Hash[String, untyped]',
    untyped: 'untyped'
  }.freeze #: Hash[scalar, String]

  UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/ #: Regexp

  RANGES = { int32: -(2**31)..((2**31) - 1), int16: -(2**15)..((2**15) - 1) }.freeze #: Hash[Symbol, Range[Integer]]

  NARROWED = {
    uuid: 'String (a UUID)',
    **RANGES.transform_values { |range| "Integer (#{range.begin} to #{range.end})" }
  }.freeze #: Hash[Symbol, String]

  # @rbs spec: untyped
  # @rbs return: t
  def read(spec)
    case spec
    when Scalar, Enum, Nullable, ArrayOf, Union then spec
    when Named, Partial then usable(spec)
    when Symbol then scalar(spec)
    when Array then list(spec)
    when Class then usable(named(spec))
    else raise Invalid, "#{spec.inspect} isn't a type. Use a type such as :string, or a Skyward.data class"
    end
  end

  # @rbs types: Array[t]
  # @rbs return: t
  def union(types)
    members = types.flat_map { |type| type.is_a?(Union) ? type.types : [type] }
    return Nullable.new(type: union(members.map { |member| present(member) })) if members.any?(Nullable)

    distinct = members.uniq
    distinct.one? ? distinct.fetch(0) : Union.new(types: distinct.freeze)
  end

  # @rbs type: t
  # @rbs return: t
  def present(type) = type.is_a?(Nullable) ? type.type : type

  # @rbs type: t
  # @rbs default: untyped
  # @rbs return: bool
  def required?(type, default) = default.nil? && !type.is_a?(Nullable)

  # @rbs type: t
  # @rbs root: String
  # @rbs return: String
  def written(type, root: '')
    case type
    when Scalar then CLASSES.fetch(type.name).gsub(/\b[A-Z]\w*/) { |name| "#{root}#{name}" }
    when Enum then type.values.map(&:inspect).join(' | ')
    when Nullable
      inner = written(type.type, root:)
      type.type.is_a?(Union) || type.type.is_a?(Enum) ? "(#{inner})?" : "#{inner}?"
    when ArrayOf then "#{root}Array[#{written(type.type, root:)}]"
    when Named then "#{root}#{type.klass.name}"
    when Partial then "#{root}#{type.klass.name}::partial"
    else type.types.map { |member| written(member, root:) }.join(' | ')
    end
  end

  # @rbs type: t
  # @rbs value: untyped
  # @rbs return: bool
  def fits?(type, value)
    case type
    when Scalar then holds?(type.name, value)
    when Enum then type.values.any? { |listed| listed.eql?(value) }
    when Nullable then value.nil? || fits?(type.type, value)
    when ArrayOf then value.is_a?(Array) && value.all? { |item| fits?(type.type, item) }
    when Named then value.is_a?(type.klass)
    when Partial then value.is_a?(Hash)
    else type.types.any? { |member| fits?(member, value) }
    end
  end

  # @rbs name: scalar
  # @rbs value: untyped
  # @rbs return: bool
  def narrowed?(name, value)
    case name
    when :uuid then UUID.match?(value.b)
    when :int32, :int16 then RANGES.fetch(name).cover?(value)
    else true
    end
  end

  private

  # @rbs name: Symbol
  # @rbs return: Scalar
  def scalar(name)
    known = CLASSES.each_key.find { |candidate| candidate == name }
    return Scalar.new(name: known) if known

    closest = Skyward::Core::Diagnostics::Suggestion.closest(name.name, CLASSES.keys.map(&:name))
    raise Invalid, "#{name.inspect} isn't a type.#{" Did you mean :#{closest}?" if closest}"
  end

  # @rbs spec: Array[untyped]
  # @rbs return: ArrayOf
  def list(spec)
    unless spec.one?
      raise Invalid, "#{spec.inspect} isn't a type. A list names the one type of its items, such as [:string]"
    end

    ArrayOf.new(type: read(spec.fetch(0)))
  end

  # @rbs klass: untyped
  # @rbs return: Named
  def named(klass)
    given = klass #: untyped
    return Named.new(klass:) if given.is_a?(Shape)

    raise Invalid, "#{klass} isn't a type. Define its fields with Skyward.data"
  end

  # @rbs [T < Named | Partial] (T) -> T
  def usable(type)
    klass = type.klass
    name = klass.name #: String?
    if name.nil?
      raise Invalid,
            "a class with no name can't be a type. Assign it to a constant, such as Todo = Skyward.data { ... }"
    end
    raise Invalid, "#{name} can't be a type, because it has no fields of its own" if klass.fields.empty?

    type
  end

  # @rbs name: scalar
  # @rbs value: untyped
  # @rbs return: bool
  def holds?(name, value)
    case name
    when :string, :uuid, :bytes then value.is_a?(String) && narrowed?(name, value)
    when :integer, :int32, :int16 then value.is_a?(Integer) && narrowed?(name, value)
    when :float then value.is_a?(Float)
    when :decimal then value.is_a?(BigDecimal)
    when :boolean then [true, false].include?(value)
    when :date then value.instance_of?(Date)
    when :time then value.is_a?(Time)
    when :json then value.is_a?(Hash)
    else true
    end
  end
end
