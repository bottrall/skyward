# frozen_string_literal: true

module Skyward::ORM::Tables::Values
  extend self

  ACCEPTED = {
    integer: [Integer],
    float: [Float, Integer],
    decimal: [BigDecimal, Integer],
    string: [String],
    boolean: [TrueClass, FalseClass],
    date: [Date],
    time: [Time],
    uuid: [String],
    bytes: [String],
    int32: [Integer],
    int16: [Integer]
  }.freeze #: Hash[Symbol, Array[Module]]

  WRITTEN = {
    **Skyward::Core::Types::CLASSES,
    uuid: 'uuid',
    bytes: 'bytes',
    int32: 'int32',
    int16: 'int16'
  }.freeze #: Hash[Symbol, String]

  WHOLE = {
    json: "a #{WRITTEN.fetch(:json)}",
    array: 'an Array'
  }.freeze #: Hash[Symbol, String]

  UNTYPED = 'untyped, which takes any value but a Hash, an expression or a nested Array' #: String

  UNTYPED_WRITE = 'untyped, which takes any one value but an Array, a Hash, an expression or a Range' #: String

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs value: untyped
  # @rbs return: String?
  def mismatch(table, column, value)
    whole = WHOLE[column.type]
    if whole && !value.nil?
      return "#{table}.#{column.name} is #{whole} column, which where matches only to nil. " \
             'Match its contents with an SQL string.'
    end
    return if value.is_a?(Skyward::ORM::Queries::Clauses)

    refused = candidates(value).reject { |candidate| accepts?(column, candidate) }
    return if refused.empty?

    refusal(table, column, refused.first, UNTYPED)
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs value: untyped
  # @rbs return: String?
  def write_mismatch(table, column, value)
    return json_mismatch(table, column, value) if column.type == :json && !value.nil?
    return array_mismatch(table, column, value) if column.type == :array && !value.nil?
    return if accepts?(column, value) && !value.is_a?(Range)

    refusal(table, column, value, UNTYPED_WRITE)
  end

  # @rbs value: untyped
  # @rbs return: String?
  def uncomparable(value)
    refused = candidates(value).find { |candidate| unbindable(candidate) }
    "An expression compares with single values, not #{refused.inspect} (#{refused.class})" if refused
  end

  # @rbs value: untyped
  # @rbs return: String?
  def unbindable(value)
    case value
    when Array then 'an Array'
    when Hash then 'a Hash'
    when Skyward::ORM::Expression, Skyward::ORM::Queries::Clauses then 'an expression'
    end
  end

  # @rbs value: untyped
  # @rbs return: Array[untyped]
  def candidates(value)
    case value
    when Array then value
    when Range then [value.begin, value.end].compact
    else [value]
    end
  end

  private

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs value: untyped
  # @rbs return: String?
  def array_mismatch(table, column, value)
    return refusal(table, column, value, UNTYPED_WRITE) unless value.is_a?(Array)

    element = item(column)
    index = value.index do |entry|
      !accepts?(element, entry) || (entry.is_a?(Float) && entry.infinite?)
    end
    return unless index

    "#{refusal(table, column, value.fetch(index), UNTYPED_WRITE)} at #{column.name}[#{index}]"
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs return: Skyward::ORM::Tables::Column
  def item(column)
    type = column.element #: Skyward::ORM::Tables::column_type
    column.with(type:, nullable: false, element: nil)
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs value: untyped
  # @rbs return: String?
  def json_mismatch(table, column, value)
    return refusal(table, column, value, UNTYPED_WRITE) unless value.is_a?(Hash)

    found = lossy(value, column.name.name)
    return unless found

    refused, at = found
    "#{refusal(table, column, refused, UNTYPED_WRITE)} #{at}"
  end

  # @rbs value: untyped
  # @rbs path: String
  # @rbs return: [untyped, String]?
  def lossy(value, path)
    case value
    when nil, true, false, Integer, String then nil
    when Float then [value, "at #{path}"] unless value.finite?
    when Array then value.each_with_index.lazy.filter_map { |item, index| lossy(item, "#{path}[#{index}]") }.first
    when Hash
      value.lazy.filter_map do |key, item|
        if key.is_a?(String) then lossy(item, "#{path}[#{key.inspect}]")
        else [key, "as a key of #{path}"] #: [untyped, String]
        end
      end.first
    else [value, "at #{path}"]
    end
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs value: untyped
  # @rbs untyped: String
  # @rbs return: String
  def refusal(table, column, value, untyped)
    "#{table}.#{column.name} is #{written(column, untyped)}, not #{value.inspect} (#{value.class})"
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs value: untyped
  # @rbs return: bool
  def accepts?(column, value)
    if column.type == :untyped then unbindable(value).nil?
    elsif value.nil? then column.nullable
    elsif Skyward::ORM::Tables::Columns::UNIONS.include?(column.type)
      Skyward::Core::Types.fits?(Skyward::Core::Types::Enum.new(values: column.union), value)
    else ACCEPTED.fetch(column.type).any? { |klass| value.is_a?(klass) } && holds?(column.type, value)
    end
  end

  # @rbs type: Skyward::ORM::Tables::column_type
  # @rbs value: untyped
  # @rbs return: bool
  def holds?(type, value)
    case type
    when :float, :decimal then value.is_a?(Integer) || !value.nan?
    when :uuid, :int32, :int16 then Skyward::Core::Types.narrowed?(type, value)
    when :date then value.instance_of?(Date)
    else true
    end
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs untyped: String
  # @rbs return: String
  def written(column, untyped)
    case column.type
    when :untyped then untyped
    when :enum, :string_enum, :integer_enum
      union = column.union.map(&:inspect).join(' | ')
      column.nullable ? "(#{union})?" : union
    when :array then "Array[#{written(item(column), untyped)}]#{'?' if column.nullable}"
    else "#{WRITTEN.fetch(column.type)}#{'?' if column.nullable}"
    end
  end
end
