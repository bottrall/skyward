# frozen_string_literal: true

module Skyward::ORM::Tables::Loaded
  extend self

  # @rbs root: singleton(Skyward::ORM::Record)
  # @rbs return: Array[singleton(Skyward::ORM::Record)]
  def table_classes(root)
    descendants(root).select { |klass| klass.schema.table && current?(klass) }.sort_by(&:to_s)
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs return: Array[singleton(Skyward::ORM::Record)]
  def descendants(klass)
    subclasses = klass.subclasses #: Array[singleton(Skyward::ORM::Record)]
    subclasses.flat_map { |subclass| [subclass, *descendants(subclass)] }
  end

  private

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs return: bool
  def current?(klass)
    name = klass.name
    name.nil? || Skyward::ORM::Tables::Sources.temporary?(name) || klass.equal?(loaded_constant(name))
  end

  # @rbs name: String
  # @rbs namespace: Module
  # @rbs return: untyped
  def loaded_constant(name, namespace = Object)
    constant, _separator, nested = name.partition('::')
    return if !namespace.const_defined?(constant, false) || namespace.autoload?(constant, false)

    found = namespace.const_get(constant, false)
    nested.empty? ? found : loaded_constant(nested, found)
  end
end
