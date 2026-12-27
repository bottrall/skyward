# frozen_string_literal: true

# @rbs generic in T
class Skyward::API::EventStream
  # @rbs @bytes: Skyward::API::ByteStream
  # @rbs @encode: ^(untyped) -> String

  # @rbs bytes: Skyward::API::ByteStream
  # @rbs encode: ^(untyped) -> String
  # @rbs return: void
  def initialize(bytes, encode:)
    @bytes = bytes
    @encode = encode
    freeze
  end

  # @rbs data: T
  # @rbs event: String?
  # @rbs id: String?
  # @rbs return: void
  def push(data, event: nil, id: nil)
    fields = { id:, event: }.compact.map { |name, value| field(name, value) }
    @bytes.write([*fields, "data: #{@encode.call(data)}\n", "\n"].join)
  end

  # @rbs return: void
  def ping = @bytes.write(":\n\n")

  private

  # @rbs name: Symbol
  # @rbs value: String
  # @rbs return: String
  def field(name, value)
    if value.match?(/[\r\n\0]/)
      raise ArgumentError, "An event's #{name}: can't contain a line break or a null: #{value.inspect}"
    end

    "#{name}: #{value}\n"
  end
end
