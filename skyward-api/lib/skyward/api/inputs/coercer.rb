# frozen_string_literal: true

require 'date'
require 'json'

module Skyward::API::Inputs::Coercer
  extend self

  # @rbs!
  #   type result = Ok | Invalid
  #   type t = ^(untyped raw, String at) -> result
  #   type seen = Hash[[Integer, Integer], result]
  #   type coercer = ^(untyped raw, String at, seen seen) -> result
  #   type unions = Hash[[Skyward::Core::Types::Union, bool], coercer]

  Error = Data.define(
    :at, #: String
    :message #: String
  )

  Ok = Data.define(
    :value #: untyped
  )

  Invalid = Data.define(
    :errors #: Array[Error]
  )

  MAX_ERRORS = 1_000 #: Integer

  MAX_SHOWN = 200 #: Integer

  MEMBER_MISFIT = Invalid.new(errors: [Error.new(at: '', message: "doesn't fit")]) #: Invalid

  INTEGER = /\A-?\d+\z/ #: Regexp

  DECIMAL = /\A-?\d+(?:\.\d+)?\z/ #: Regexp

  BOOLEANS = { 'true' => true, 'false' => false, '1' => true, '0' => false }.freeze #: Hash[String, bool]

  DATE = /\A(\d{4})-(\d{2})-(\d{2})\z/ #: Regexp

  TIME = /
    \A(\d{4}-\d{2}-\d{2})
    T([01]\d|2[0-3]):([0-5]\d):([0-5]\d)(?:\.(\d{1,9})\d*+)?
    (Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)\z
  /x #: Regexp

  FORMATS = {
    date: 'Date (YYYY-MM-DD)',
    time: 'Time (ISO 8601)',
    decimal: 'BigDecimal (a decimal string, such as "12.50")',
    bytes: 'String (base64)',
    **Skyward::Core::Types::NARROWED
  }.freeze #: Hash[Skyward::Core::Types::scalar, String]

  # @rbs type: Skyward::Core::Types::t
  # @rbs strings: bool
  # @rbs field: Skyward::Core::Types::Field?
  # @rbs return: t
  def compile(type, strings:, field: nil)
    built, = build(type, strings, false, {})
    coercer = field ? limited(built, field) : built
    ->(raw, at) { coercer.call(raw, at, {}) }
  end

  # @rbs type: Skyward::Core::Types::t
  # @rbs default: untyped
  # @rbs at: String
  # @rbs return: result
  def absent(type, default, at)
    return Invalid.new(errors: [Error.new(at:, message: 'is required')]) if Skyward::Core::Types.required?(
      type,
      default
    )

    Ok.new(value: default)
  end

  # @rbs results: Hash[Symbol, result]
  # @rbs return: result
  def combine(results)
    errors = errors(results.values)
    return Invalid.new(errors:) unless errors.empty?

    ok = results #: Hash[Symbol, Ok]
    Ok.new(value: ok.transform_values(&:value))
  end

  private

  # @rbs type: Skyward::Core::Types::t
  # @rbs strings: bool
  # @rbs member: bool
  # @rbs unions: unions
  # @rbs return: [coercer, unions]
  def build(type, strings, member, unions)
    expected = expectation(type) unless member
    limit = member ? 1 : MAX_ERRORS
    case type
    when Skyward::Core::Types::Scalar then [scalar(parser(type.name, strings), expected), unions]
    when Skyward::Core::Types::Enum then [enum(type.values, expected), unions]
    when Skyward::Core::Types::Nullable then wrap(type.type, strings, member, unions) { |inner| nullable(inner) }
    when Skyward::Core::Types::ArrayOf
      wrap(type.type, strings, member, unions) { |item| array(item, strings, limit, expected) }
    when Skyward::Core::Types::Named
      klass = type.klass #: untyped
      fields(klass.fields, strings, member, unions) do |typed|
        object(typed, limit, expected, partial: false) { |values| klass.new(**values) }
      end
    when Skyward::Core::Types::Partial
      fields(type.klass.fields, strings, member, unions) do |typed|
        object(typed, limit, expected, partial: true, &:itself)
      end
    else union_of(type, strings, member, unions, expected)
    end
  end

  # @rbs type: Skyward::Core::Types::t
  # @rbs strings: bool
  # @rbs member: bool
  # @rbs unions: unions
  # @rbs &: (coercer) -> coercer
  # @rbs return: [coercer, unions]
  def wrap(type, strings, member, unions)
    coercer, built = build(type, strings, member, unions)
    [yield(coercer), built]
  end

  # @rbs fields: Array[Skyward::Core::Types::Field]
  # @rbs strings: bool
  # @rbs member: bool
  # @rbs unions: unions
  # @rbs &: (Array[[Skyward::Core::Types::Field, coercer]]) -> coercer
  # @rbs return: [coercer, unions]
  def fields(fields, strings, member, unions)
    coercers, built = build_all(fields.map(&:type), strings, member, unions)
    [yield(fields.map.with_index { |field, index| [field, limited(coercers.fetch(index), field)] }), built]
  end

  # @rbs coercer: coercer
  # @rbs field: Skyward::Core::Types::Field
  # @rbs return: coercer
  def limited(coercer, field)
    return coercer unless field.length || field.range

    lambda do |raw, at, seen|
      result = coercer.call(raw, at, seen)
      message = Skyward::Core::Types::Fields.refusal(field, result.value) if result.is_a?(Ok)
      message ? Invalid.new(errors: [Error.new(at:, message:)]) : result
    end
  end

  # @rbs type: Skyward::Core::Types::Union
  # @rbs strings: bool
  # @rbs member: bool
  # @rbs unions: unions
  # @rbs expected: String?
  # @rbs return: [coercer, unions]
  def union_of(type, strings, member, unions, expected)
    key = [type, member] #: [Skyward::Core::Types::Union, bool]
    cached = unions[key]
    return [cached, unions] if cached

    coercers, built = build_all(type.types, strings, true, unions)
    coercer = union(coercers, member, expected)
    [coercer, built.merge(key => coercer)]
  end

  # @rbs types: Array[Skyward::Core::Types::t]
  # @rbs strings: bool
  # @rbs member: bool
  # @rbs unions: unions
  # @rbs return: [Array[coercer], unions]
  def build_all(types, strings, member, unions)
    none = [[], unions] #: [Array[coercer], unions]
    types.reduce(none) do |(coercers, so_far), type|
      coercer, built = build(type, strings, member, so_far)
      [coercers + [coercer], built]
    end
  end

  # @rbs parse: ^(untyped) -> Ok?
  # @rbs expected: String?
  # @rbs return: coercer
  def scalar(parse, expected) = ->(raw, at, _seen) { parse.call(raw) || mismatch(expected, raw, at) }

  # @rbs name: Skyward::Core::Types::scalar
  # @rbs strings: bool
  # @rbs return: ^(untyped) -> Ok?
  def parser(name, strings)
    case name
    when :integer then ->(raw) { integer(raw, strings) }
    when :int32, :int16
      ->(raw) { integer(raw, strings)&.then { |ok| ok if Skyward::Core::Types.narrowed?(name, ok.value) } }
    when :float then ->(raw) { float(raw, strings) }
    when :boolean then ->(raw) { bool(raw, strings) }
    when :string then ->(raw) { Ok.new(value: raw) if raw.is_a?(String) }
    when :date then ->(raw) { date(raw) }
    when :time then ->(raw) { time(raw) }
    when :decimal then ->(raw) { decimal(raw) }
    when :uuid then ->(raw) { Ok.new(value: raw) if raw.is_a?(String) && Skyward::Core::Types.narrowed?(:uuid, raw) }
    when :bytes then ->(raw) { bytes(raw) }
    when :json then ->(raw) { Ok.new(value: raw) if raw.is_a?(Hash) }
    else ->(raw) { Ok.new(value: strings && raw.is_a?(Array) ? raw.last : raw) }
    end
  end

  # @rbs raw: untyped
  # @rbs strings: bool
  # @rbs return: Ok?
  def integer(raw, strings)
    case raw
    when Integer then Ok.new(value: raw)
    when String then Ok.new(value: raw.to_i) if strings && INTEGER.match?(raw.b)
    end
  end

  # @rbs raw: untyped
  # @rbs strings: bool
  # @rbs return: Ok?
  def float(raw, strings)
    number =
      case raw
      when Integer, Float then raw.to_f
      when String then Float(raw, exception: false) if strings
      end
    Ok.new(value: number) if number&.finite?
  end

  # @rbs raw: untyped
  # @rbs strings: bool
  # @rbs return: Ok?
  def bool(raw, strings)
    case raw
    when true, false then Ok.new(value: raw)
    when String then Ok.new(value: BOOLEANS.fetch(raw)) if strings && BOOLEANS.key?(raw)
    end
  end

  # @rbs raw: untyped
  # @rbs return: Ok?
  def date(raw)
    match = DATE.match(raw.b) if raw.is_a?(String)
    return unless match

    year, month, day = match.captures.map(&:to_i) #: [Integer, Integer, Integer]
    Ok.new(value: Date.new(year, month, day)) if Date.valid_date?(year, month, day)
  end

  # @rbs raw: untyped
  # @rbs return: Ok?
  def time(raw)
    match = TIME.match(raw.b) if raw.is_a?(String)
    # Time.new rolls a day that doesn't exist into the next month: https://bugs.ruby-lang.org/issues/21307
    day = date(match[1]) if match
    return unless match && day

    _, hour, minute, second, fraction, zone = match.captures
    on = day.value
    seconds = Rational("#{second}.#{fraction || 0}")
    Ok.new(value: Time.new(on.year, on.month, on.day, hour.to_i, minute.to_i, seconds, zone))
  end

  # @rbs raw: untyped
  # @rbs return: Ok?
  def decimal(raw)
    Ok.new(value: BigDecimal(raw)) if raw.is_a?(String) && DECIMAL.match?(raw.b)
  end

  # @rbs raw: untyped
  # @rbs return: Ok?
  def bytes(raw)
    Ok.new(value: raw.unpack1('m0')) if raw.is_a?(String)
  rescue ArgumentError
    nil
  end

  # @rbs values: Array[Symbol | String]
  # @rbs expected: String?
  # @rbs return: coercer
  def enum(values, expected)
    by_name = values.to_h { |value| [value.to_s, value] }
    lambda do |raw, at, _seen|
      value = by_name.fetch(raw, nil)
      value ? Ok.new(value:) : mismatch(expected, raw, at)
    end
  end

  # @rbs coercer: coercer
  # @rbs return: coercer
  def nullable(coercer) = ->(raw, at, seen) { raw.nil? ? Ok.new(value: nil) : coercer.call(raw, at, seen) }

  # @rbs item: coercer
  # @rbs strings: bool
  # @rbs limit: Integer
  # @rbs expected: String?
  # @rbs return: coercer
  def array(item, strings, limit, expected)
    lambda do |raw, at, seen|
      values =
        case raw
        when Array then raw
        when String then [raw] if strings
        end
      next mismatch(expected, raw, at) unless values

      collected(items(values, item, limit, seen) { |index| "#{at}[#{index}]" }, &:itself)
    end
  end

  # @rbs values: Array[untyped]
  # @rbs item: coercer
  # @rbs limit: Integer
  # @rbs seen: seen
  # @rbs &: (Integer) -> String
  # @rbs return: Array[result]
  def items(values, item, limit, seen)
    none = [[], 0] #: [Array[result], Integer]
    coerced = values.each_with_index.reduce(none) do |state, (value, index)|
      done, count = state
      break state if count >= limit

      result = item.call(value, yield(index), seen)
      [done << result, count + errors([result]).size]
    end
    coerced.first
  end

  # @rbs results: Array[result]
  # @rbs &: (Array[untyped]) -> untyped
  # @rbs return: result
  def collected(results)
    errors = errors(results)
    return Invalid.new(errors:) unless errors.empty?

    ok = results #: Array[Ok]
    Ok.new(value: yield(ok.map(&:value)))
  end

  # @rbs fields: Array[[Skyward::Core::Types::Field, coercer]]
  # @rbs limit: Integer
  # @rbs expected: String?
  # @rbs partial: bool
  # @rbs &: (Hash[Symbol, untyped]) -> untyped
  # @rbs return: coercer
  def object(fields, limit, expected, partial:, &)
    lambda do |raw, at, seen|
      next mismatch(expected, raw, at) unless raw.is_a?(Hash)

      none = [[], 0] #: [Array[[Symbol, result]], Integer]
      coerced = fields.reduce(none) do |state, (field, coercer)|
        done, count = state
        break state if count >= limit

        name = field.name.to_s
        found = "#{at}.#{name}"
        next state if partial && !raw.key?(name)

        result = raw.key?(name) ? coercer.call(raw.fetch(name), found, seen) : absent(field.type, field.default, found)
        [done << [field.name, result], count + errors([result]).size]
      end
      combined = combine(coerced.first.to_h)
      combined.is_a?(Ok) ? Ok.new(value: yield(combined.value)) : combined
    end
  end

  # @rbs coercers: Array[coercer]
  # @rbs member: bool
  # @rbs expected: String?
  # @rbs return: coercer
  def union(coercers, member, expected)
    fit = lambda do |raw, at, seen|
      coercers.lazy.map { |coercer| coercer.call(raw, at, seen) }.find { |result| result.is_a?(Ok) } ||
        mismatch(expected, raw, at)
    end
    return fit unless member

    ->(raw, at, seen) { seen[[fit.__id__, raw.__id__]] ||= fit.call(raw, at, seen) }
  end

  # @rbs results: Array[result]
  # @rbs return: Array[Error]
  def errors(results) = results.flat_map { |result| result.is_a?(Invalid) ? result.errors : [] }

  # @rbs type: Skyward::Core::Types::t
  # @rbs return: String
  def expectation(type)
    case type
    when Skyward::Core::Types::Scalar then FORMATS.fetch(type.name) { Skyward::Core::Types.written(type) }
    when Skyward::Core::Types::Partial then type.klass.to_s
    else cut(Skyward::Core::Types.written(type))
    end
  end

  # @rbs text: String
  # @rbs return: String
  def cut(text) = text.length > MAX_SHOWN ? "#{text[0, MAX_SHOWN - 1]}…" : text

  # @rbs expected: String?
  # @rbs raw: untyped
  # @rbs at: String
  # @rbs return: Invalid
  def mismatch(expected, raw, at)
    return MEMBER_MISFIT unless expected

    got = JSON.generate(raw.is_a?(String) ? raw.scrub : raw, allow_nan: true, max_nesting: false)
    Invalid.new(errors: [Error.new(at:, message: "expected #{expected}, got #{got}")])
  end
end
