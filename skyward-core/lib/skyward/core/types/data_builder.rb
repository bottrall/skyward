# frozen_string_literal: true

class Skyward::Core::Types::DataBuilder
  include Skyward::Core::Types::Words
  include Skyward::Core::Types::Shape

  # @rbs name: Symbol
  # @rbs type: Skyward::Core::Types::spec
  # @rbs description: String?
  # @rbs default: untyped
  # @rbs length: Range[Integer?]?
  # @rbs range: Range[Integer?]?
  # @rbs example: untyped
  # @rbs return: void
  def field(name, type, description: nil, default: nil, length: nil, range: nil, example: nil)
    add_fields([Skyward::Core::Types::Fields.build(name, type, description:, default:, length:, range:, example:)])
  rescue Skyward::Core::Types::Invalid => e
    raise ArgumentError, "Skyward.data field #{name.inspect}: #{e.message}"
  end

  # @rbs source: bot
  # @rbs *names: Symbol
  # @rbs return: void
  def pick(source, *names)
    add_fields(Skyward::Core::Types::Fields.picked(source, names))
  rescue Skyward::Core::Types::Invalid => e
    raise ArgumentError, "Skyward.data pick #{names.map(&:inspect).join(', ')}: #{e.message}"
  end
end
