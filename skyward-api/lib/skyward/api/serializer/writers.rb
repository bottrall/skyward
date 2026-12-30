# frozen_string_literal: true

require 'time'

module Skyward::API::Serializer::Writers
  extend self

  Writer = Data.define(
    :name, #: String
    :fits, #: ^(untyped) -> bool
    :write #: ^(untyped) -> untyped
  )

  Misfit = Data.define(
    :at, #: String
    :expected, #: String
    :got #: String
  )

  ANYTHING = Object.new.freeze #: Object

  RESPONSES = [
    Skyward::API::Responses::Created,
    Skyward::API::Responses::Events,
    Skyward::API::Responses::Bytes,
    *Skyward::API::Endpoints::Answers::RESPONSES.each_value.map(&:klass)
  ].freeze #: Array[Class]

  # @rbs type: Skyward::Core::Types::t
  # @rbs return: Writer
  def writer(type)
    case type
    when Skyward::Core::Types::Scalar then scalar(type)
    when Skyward::Core::Types::Enum then enum(type)
    when Skyward::Core::Types::Nullable then nullable(type)
    when Skyward::Core::Types::ArrayOf then array(writer(type.type), Skyward::Core::Types.written(type))
    when Skyward::Core::Types::Named then named(type)
    when Skyward::Core::Types::Partial then partial(type)
    else union(type.types.map { |member| writer(member) })
    end
  end

  # @rbs members: Array[Writer]
  # @rbs return: Writer
  def union(members)
    name = members.map(&:name).join(' | ')
    anything, exact = members.partition { |member| member.fits.call(ANYTHING) }
    Writer.new(
      name:,
      fits: ->(value) { members.any? { |member| member.fits.call(value) } },
      write: lambda do |value|
        fitting = (exact + anything).select { |candidate| candidate.fits.call(value) }
        fitting.empty? ? misfit(name, value) : first_written(fitting, value)
      end
    )
  end

  # @rbs name: String
  # @rbs fits: ^(untyped) -> bool
  # @rbs write: ^(untyped) -> untyped
  # @rbs return: Writer
  def checked(name, fits, write)
    Writer.new(name:, fits:, write: ->(value) { fits.call(value) ? write.call(value) : misfit(name, value) })
  end

  # @rbs name: String
  # @rbs fits: ^(untyped) -> bool
  # @rbs return: Writer
  def unchanged(name, fits)
    Writer.new(name:, fits:, write: ->(value) { fits.call(value) ? value : misfit(name, value) })
  end

  # @rbs step: String
  # @rbs written: untyped
  # @rbs return: untyped
  def within(step, written) = written.is_a?(Misfit) ? written.with(at: "#{step}#{written.at}") : written

  private

  # @rbs fitting: Array[Writer]
  # @rbs value: untyped
  # @rbs failed: Misfit?
  # @rbs return: untyped
  def first_written(fitting, value, failed = nil)
    head, *rest = fitting
    return failed unless head

    written = head.write.call(value)
    written.is_a?(Misfit) ? first_written(rest, value, failed || written) : written
  end

  # @rbs type: Skyward::Core::Types::Scalar
  # @rbs return: Writer
  def scalar(type)
    name = Skyward::Core::Types.written(type)
    case type.name
    when :integer, :int32, :int16 then unchanged(name, ->(value) { value.is_a?(Integer) })
    when :float then unchanged(name, ->(value) { value.is_a?(Float) && value.finite? })
    when :string, :uuid then unchanged(name, ->(value) { value.is_a?(String) })
    when :boolean then unchanged(name, ->(value) { [true, false].include?(value) })
    when :date then checked(name, ->(value) { value.is_a?(Date) }, ->(value) { date(value) })
    when :time then checked(name, ->(value) { value.is_a?(Time) }, ->(value) { time(value) })
    when :decimal
      checked(name, ->(value) { value.is_a?(BigDecimal) && value.finite? }, ->(value) { decimal(value) })
    when :bytes then checked(name, ->(value) { value.is_a?(String) }, ->(value) { [value].pack('m0') })
    when :json then checked(name, ->(value) { value.is_a?(Hash) }, ->(value) { untyped(value) })
    else Writer.new(name:, fits: ->(value) { !response?(value) }, write: ->(value) { untyped(value) })
    end
  end

  # @rbs value: untyped
  # @rbs return: bool
  def response?(value) = RESPONSES.any? { |klass| value.is_a?(klass) }

  # @rbs type: Skyward::Core::Types::Enum
  # @rbs return: Writer
  def enum(type)
    json = type.values.to_h { |value| [value, value.is_a?(Symbol) ? value.name : value] } #: Hash[untyped, untyped]
    checked(Skyward::Core::Types.written(type), ->(value) { json.key?(value) }, ->(value) { json.fetch(value) })
  end

  # @rbs type: Skyward::Core::Types::Nullable
  # @rbs return: Writer
  def nullable(type)
    inner = writer(type.type)
    Writer.new(
      name: Skyward::Core::Types.written(type),
      fits: ->(value) { value.nil? || inner.fits.call(value) },
      write: ->(value) { value.nil? ? nil : inner.write.call(value) }
    )
  end

  # @rbs item: Writer
  # @rbs name: String
  # @rbs return: Writer
  def array(item, name)
    checked(name, ->(value) { value.is_a?(Array) }, ->(value) { items(value, &item.write) })
  end

  # @rbs type: Skyward::Core::Types::Named
  # @rbs return: Writer
  def named(type)
    klass = type.klass
    writers = fields(klass)
    checked(
      Skyward::Core::Types.written(type),
      ->(value) { value.is_a?(klass) },
      ->(value) { object(writers) { |name, writer| writer.write.call(value.public_send(name)) } }
    )
  end

  # @rbs type: Skyward::Core::Types::Partial
  # @rbs return: Writer
  def partial(type)
    writers = fields(type.klass)
    checked(
      Skyward::Core::Types.written(type),
      ->(value) { value.is_a?(Hash) },
      ->(value) { object(writers.slice(*value.keys)) { |name, writer| writer.write.call(value.fetch(name)) } }
    )
  end

  # @rbs shape: Skyward::Core::Types::Shape
  # @rbs return: Hash[Symbol, Writer]
  def fields(shape) = shape.fields.to_h { |field| [field.name, writer(field.type)] }

  # @rbs value: Date
  # @rbs return: String
  def date(value) = value.strftime('%Y-%m-%d')

  # @rbs value: Time
  # @rbs return: String
  def time(value) = value.getutc.iso8601(6)

  # @rbs value: BigDecimal
  # @rbs return: String
  def decimal(value) = value.to_s('F')

  # @rbs value: untyped
  # @rbs return: untyped
  def untyped(value)
    case value
    when nil, true, false, Integer, Float, String then value
    when Symbol then value.name
    when Date then date(value)
    when Time then time(value)
    when BigDecimal then value.finite? ? decimal(value) : misfit('BigDecimal', value)
    when Hash then object(value) { |_, item| untyped(item) }
    when Array then items(value) { |item| untyped(item) }
    else value.respond_to?(:to_h) ? untyped(value.to_h) : misfit('something with to_h', value)
    end
  end

  # @rbs values: Array[untyped]
  # @rbs &: (untyped) -> untyped
  # @rbs return: untyped
  def items(values, &)
    written = values.map(&)
    index = written.index { |item| item.is_a?(Misfit) }
    index ? within("[#{index}]", written.fetch(index)) : written
  end

  # @rbs entries: Enumerable[[untyped, untyped]]
  # @rbs &: (untyped, untyped) -> untyped
  # @rbs return: untyped
  def object(entries, &)
    entries.to_h do |key, entry|
      written = yield(key, entry)
      return within(".#{key}", written) if written.is_a?(Misfit)

      [key, written]
    end
  end

  # @rbs expected: String
  # @rbs value: untyped
  # @rbs return: Misfit
  def misfit(expected, value)
    got =
      case value
      when nil, true, false, Symbol, Integer, Float then value.inspect
      when BigDecimal then decimal(value)
      else value.class.inspect
      end
    Misfit.new(at: '', expected:, got:)
  end
end
