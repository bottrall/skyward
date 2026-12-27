# frozen_string_literal: true

require 'json'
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

  MEMBER_STEP = ->(name) { ".#{name}" } #: ^(untyped) -> String
  KEY_STEP = ->(key) { "[#{JSON.generate(key)}]" } #: ^(untyped) -> String

  # @rbs type: Skyward::Core::Types::t
  # @rbs return: Writer
  def writer(type)
    case type
    when Skyward::Core::Types::Scalar then scalar(type.name)
    when Skyward::Core::Types::Literal then literal(type.value)
    when Skyward::Core::Types::Enum then enum(type.symbols)
    when Skyward::Core::Types::Nullable then nullable(type.type)
    when Skyward::Core::Types::ArrayOf then array(writer(type.type))
    when Skyward::Core::Types::HashOf then hash_of(writer(type.type))
    when Skyward::Core::Types::Record then record(type.fields)
    when Skyward::Core::Types::Named then named(type)
    when Skyward::Core::Types::Union then union(type.types.map { |member| writer(member) })
    else writer(type.type)
    end
  end

  # @rbs members: Array[Writer]
  # @rbs return: Writer
  def union(members)
    name = members.map(&:name).join(' | ')
    Writer.new(
      name:,
      fits: ->(value) { members.any? { |member| member.fits.call(value) } },
      write: lambda do |value|
        fitting = members.select { |candidate| candidate.fits.call(value) }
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

  # @rbs name: Skyward::Core::Types::scalar
  # @rbs return: Writer
  def scalar(name)
    case name
    when :integer then unchanged('Integer', ->(value) { value.is_a?(Integer) })
    when :float then unchanged('Float', ->(value) { value.is_a?(Float) && value.finite? })
    when :string then unchanged('String', ->(value) { value.is_a?(String) })
    when :bool then unchanged('bool', ->(value) { [true, false].include?(value) })
    when :date then checked('Date', ->(value) { value.is_a?(Date) }, ->(value) { date(value) })
    when :time then checked('Time', ->(value) { value.is_a?(Time) }, ->(value) { time(value) })
    when :decimal
      checked('BigDecimal', ->(value) { value.is_a?(BigDecimal) && value.finite? }, ->(value) { decimal(value) })
    else Writer.new(name: 'untyped', fits: ->(_) { true }, write: ->(value) { untyped(value) })
    end
  end

  # @rbs value: Skyward::Core::Types::literal
  # @rbs return: Writer
  def literal(value)
    unchanged(value.inspect, ->(given) { value.eql?(given) })
  end

  # @rbs symbols: Array[Symbol]
  # @rbs return: Writer
  def enum(symbols)
    names = symbols.to_h { |symbol| [symbol, symbol.name] }
    checked(symbols.map(&:inspect).join(' | '), ->(value) { names.key?(value) }, ->(value) { names.fetch(value) })
  end

  # @rbs type: Skyward::Core::Types::t
  # @rbs return: Writer
  def nullable(type)
    inner = writer(type)
    grouped = type.is_a?(Skyward::Core::Types::Union) ||
              (type.is_a?(Skyward::Core::Types::Enum) && type.symbols.size > 1)
    Writer.new(
      name: grouped ? "(#{inner.name})?" : "#{inner.name}?",
      fits: ->(value) { value.nil? || inner.fits.call(value) },
      write: ->(value) { value.nil? ? nil : inner.write.call(value) }
    )
  end

  # @rbs item: Writer
  # @rbs return: Writer
  def array(item)
    checked("Array[#{item.name}]", ->(value) { value.is_a?(Array) }, ->(value) { items(value, &item.write) })
  end

  # @rbs value: Writer
  # @rbs return: Writer
  def hash_of(value)
    checked(
      "Hash[String, #{value.name}]",
      ->(given) { given.is_a?(Hash) && given.each_key.all? { |key| key.is_a?(String) || key.is_a?(Symbol) } },
      lambda do |given|
        object(given.map { |key, entry| [key.to_s, entry] }, KEY_STEP) { |_, entry| value.write.call(entry) }
      end
    )
  end

  # @rbs fields: Array[Skyward::Core::Types::Field]
  # @rbs return: Writer
  def record(fields)
    writers = fields.map { |field| [field.name, writer(field.type)] } #: Array[[Symbol, Writer]]
    optional = fields.reject(&:required).map(&:name)
    declared = writers.map { |name, writer| "#{'?' if optional.include?(name)}#{name}: #{writer.name}" }
    checked(
      "{ #{declared.join(', ')} }",
      ->(value) { value.is_a?(Hash) },
      lambda do |value|
        expected = writers.select { |name, _| value.key?(name) || !optional.include?(name) }
        object(expected) { |name, writer| member(value, name, writer) }
      end
    )
  end

  # @rbs hash: Hash[untyped, untyped]
  # @rbs name: Symbol
  # @rbs writer: Writer
  # @rbs return: untyped
  def member(hash, name, writer)
    return Misfit.new(at: '', expected: writer.name, got: 'nothing') unless hash.key?(name)

    writer.write.call(hash[name])
  end

  # @rbs type: Skyward::Core::Types::Named
  # @rbs return: Writer
  def named(type)
    klass = type.klass
    writers = type.fields.map { |field| [field.name, writer(field.type)] } #: Array[[Symbol, Writer]]
    checked(
      type.name,
      ->(value) { value.is_a?(klass) },
      ->(value) { object(writers) { |name, writer| writer.write.call(value.public_send(name)) } }
    )
  end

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
  # @rbs step: ^(untyped) -> String
  # @rbs &: (untyped, untyped) -> untyped
  # @rbs return: untyped
  def object(entries, step = MEMBER_STEP, &)
    entries.to_h do |key, entry|
      written = yield(key, entry)
      return within(step.call(key), written) if written.is_a?(Misfit)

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
