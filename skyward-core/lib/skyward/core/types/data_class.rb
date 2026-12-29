# frozen_string_literal: true

# @rbs module-self Class
module Skyward::Core::Types::DataClass
  include Skyward::Core::Types::Shape

  # @rbs fields: Array[Skyward::Core::Types::Field]
  # @rbs return: Class & Skyward::Core::Types::DataClass
  def self.define(fields)
    klass = Data.define(*fields.map(&:name)) #: untyped
    klass.extend(self)
    klass.__send__(:add_fields, fields)
    klass.include(defaults(fields))
    klass
  end

  # @rbs fields: Array[Skyward::Core::Types::Field]
  # @rbs return: Module
  private_class_method def self.defaults(fields)
    defaults = Module.new
    defaults.const_set(:DEFAULTS, fields.to_h { |field| [field.name, field.default] }.freeze)
    defaults.private_constant(:DEFAULTS)
    defaults.class_eval(initializer(fields), __FILE__, __LINE__)
    defaults
  end

  # @rbs fields: Array[Skyward::Core::Types::Field]
  # @rbs return: String
  private_class_method def self.initializer(fields)
    keywords = fields.map do |field|
      required = Skyward::Core::Types.required?(field.type, field.default)
      "#{field.name}:#{" DEFAULTS.fetch(:#{field.name})" unless required}"
    end
    "def initialize(#{keywords.join(', ')}) = super"
  end

  # @rbs return: Skyward::Core::Types::Partial
  def partial
    klass = self #: untyped
    Skyward::Core::Types::Partial.new(klass:)
  end

  private

  # @rbs subclass: Class
  # @rbs return: void
  def inherited(subclass)
    super
    raise ArgumentError,
          "a Skyward.data class can't be subclassed. Assign it to a constant, and reopen that class to add methods"
  end
end
