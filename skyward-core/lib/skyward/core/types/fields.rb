# frozen_string_literal: true

module Skyward::Core::Types::Fields
  extend self

  NAME = /\A[a-z_]\w*\z/ #: Regexp

  KEPT_BY_RUBY = /\A(?:initialize|_[1-9])\z/ #: Regexp

  NUMBERS = %i[integer float decimal int32 int16].freeze #: Array[Skyward::Core::Types::scalar]

  TEXTS = %i[string bytes].freeze #: Array[Skyward::Core::Types::scalar]

  # @rbs name: untyped
  # @rbs spec: untyped
  # @rbs description: untyped
  # @rbs default: untyped
  # @rbs length: untyped
  # @rbs range: untyped
  # @rbs example: untyped
  # @rbs return: Skyward::Core::Types::Field
  def build(name, spec, description: nil, default: nil, length: nil, range: nil, example: nil)
    unless name.is_a?(Symbol) && NAME.match?(name)
      raise Skyward::Core::Types::Invalid, "a field's name must be a Symbol, such as :title"
    end
    raise Skyward::Core::Types::Invalid, 'Ruby keeps that name for itself' if KEPT_BY_RUBY.match?(name)
    unless description.nil? || (description.is_a?(String) && !description.strip.empty?)
      raise Skyward::Core::Types::Invalid, "description: must say what the field is, not #{description.inspect}"
    end

    type = Skyward::Core::Types.read(spec)
    present = Skyward::Core::Types.present(type)
    sized = present.is_a?(Skyward::Core::Types::ArrayOf) || scalar?(present, TEXTS)
    unless length.nil? || sized
      raise Skyward::Core::Types::Invalid, 'length: is only for a :string, :bytes or list field'
    end
    raise Skyward::Core::Types::Invalid, 'range: is only for a number' unless range.nil? || scalar?(present, NUMBERS)

    field = Skyward::Core::Types::Field.new(
      name:,
      type:,
      description: description.dup.freeze,
      default: value(:default, type, default),
      length: bounds(:length, length),
      range: inclusive(present, range),
      example: value(:example, type, example)
    )
    outside = refusal(field, field.default) || refusal(field, field.example)
    raise Skyward::Core::Types::Invalid, "its default: and example: must fit its own limits: #{outside}" if outside

    field
  end

  # @rbs fields: Array[Skyward::Core::Types::Field]
  # @rbs added: Array[Skyward::Core::Types::Field]
  # @rbs return: Array[Skyward::Core::Types::Field]
  def joined(fields, added)
    all = fields + added
    names = all.map(&:name)
    repeated = names.find { |name| names.count(name) > 1 }
    raise Skyward::Core::Types::Invalid, "it already has a field #{repeated}. Define each field once" if repeated

    all.freeze
  end

  # @rbs source: untyped
  # @rbs names: Array[untyped]
  # @rbs return: Array[Skyward::Core::Types::Field]
  def picked(source, names)
    unless source.is_a?(Skyward::Core::Types::Shape)
      raise Skyward::Core::Types::Invalid, "it takes a table class or a Skyward.data class, not #{source.inspect}"
    end
    raise Skyward::Core::Types::Invalid, 'name the fields to pick, such as :title' if names.empty?

    by_name = source.fields.to_h { |field| [field.name, field] }
    names.map do |name|
      by_name.fetch(name) do
        closest = Skyward::Core::Diagnostics::Suggestion.closest(name.to_s, by_name.keys.map(&:name))
        raise Skyward::Core::Types::Invalid, "#{source} has no field #{name}.#{" Did you mean :#{closest}?" if closest}"
      end
    end
  end

  # @rbs field: Skyward::Core::Types::Field
  # @rbs value: untyped
  # @rbs return: String?
  def refusal(field, value)
    return if value.nil?

    length = field.length
    range = field.range
    size = scalar?(Skyward::Core::Types.present(field.type), [:bytes]) ? value.bytesize : value.size if length
    if length && !length.cover?(size) then "expected a length of #{written(length)}, got #{size}"
    elsif range && !range.cover?(value) then "expected #{written(range)}, got #{shown(value)}"
    end
  end

  private

  # @rbs type: Skyward::Core::Types::t
  # @rbs names: Array[Skyward::Core::Types::scalar]
  # @rbs return: bool
  def scalar?(type, names) = type.is_a?(Skyward::Core::Types::Scalar) && names.include?(type.name)

  # @rbs option: Symbol
  # @rbs type: Skyward::Core::Types::t
  # @rbs given: untyped
  # @rbs return: untyped
  def value(option, type, given)
    exact = exact(Skyward::Core::Types.present(type), given)
    unless exact.nil? || Skyward::Core::Types.fits?(type, exact)
      raise Skyward::Core::Types::Invalid, "#{option}: must be #{expected(type)}, not #{given.inspect}"
    end

    Ractor.make_shareable(exact, copy: true)
  end

  # @rbs type: Skyward::Core::Types::t
  # @rbs return: String
  def expected(type)
    written = Skyward::Core::Types.written(type)
    case type
    when Skyward::Core::Types::Scalar then Skyward::Core::Types::NARROWED.fetch(type.name, written)
    else written
    end
  end

  # @rbs type: Skyward::Core::Types::t
  # @rbs given: untyped
  # @rbs return: untyped
  def exact(type, given)
    case given
    when Integer
      if scalar?(type, [:float]) then given.to_f
      elsif scalar?(type, [:decimal]) then BigDecimal(given)
      else given
      end
    when Array then type.is_a?(Skyward::Core::Types::ArrayOf) ? given.map { |item| exact(type.type, item) } : given
    else given
    end
  end

  # @rbs type: Skyward::Core::Types::t
  # @rbs range: untyped
  # @rbs return: Range[Integer?]?
  def inclusive(type, range)
    bounds = bounds(:range, range)
    if bounds && range.end && range.exclude_end? && scalar?(type, %i[float decimal])
      raise Skyward::Core::Types::Invalid,
            "range: must include its end for a :float or a :decimal, such as 0..1, not #{range.inspect}"
    end

    bounds
  end

  # @rbs option: Symbol
  # @rbs range: untyped
  # @rbs return: Range[Integer?]?
  def bounds(option, range)
    return if range.nil?

    ends = [range.begin, range.end].compact if range.is_a?(Range)
    unless ends&.any? && ends.all?(Integer)
      raise Skyward::Core::Types::Invalid,
            "#{option}: must be a Range of Integers, such as 1..200, not #{range.inspect}"
    end

    last = range.end
    inclusive = last && range.exclude_end? ? (range.begin..(last - 1)) : range
    if ends.size == 2 && inclusive.begin > inclusive.end
      raise Skyward::Core::Types::Invalid, "#{option}: #{range.inspect} is empty"
    end

    inclusive
  end

  # @rbs range: Range[Integer?]
  # @rbs return: String
  def written(range)
    first = range.begin
    last = range.end
    if first.nil? then "at most #{last}"
    elsif last.nil? then "at least #{first}"
    elsif first == last then first.to_s
    else "#{first} to #{last}"
    end
  end

  # @rbs value: Integer | Float | BigDecimal
  # @rbs return: String
  def shown(value) = value.is_a?(BigDecimal) ? value.to_s('F') : value.to_s
end
