# frozen_string_literal: true

module Skyward::Core::Signatures::Declared
  extend self

  # @rbs declarations: Array[Skyward::Core::Signatures::Declaration]
  # @rbs directory: String
  # @rbs return: String
  def text(declarations, directory)
    own = (declarations + data_classes).select { |declaration| own?(declaration.klass, directory) }
                                       .sort_by.with_index { |declaration, index| [declaration.klass.name.to_s, index] }
    parents = own.flat_map { |declaration| parents(declaration.klass) }.uniq - own.map(&:klass)
    namespaces = parents.sort_by { |parent| parent.name.to_s }
                        .map { |parent| block(keyword(parent), parent.name.to_s, []) }
    classes = own.map do |declaration|
      klass = declaration.klass
      block('class', "#{klass.name} < ::#{klass.superclass}", declaration.body)
    end
    (namespaces + classes + picks(own.map(&:klass).uniq)).join("\n")
  end

  # @rbs fields: Array[Skyward::Core::Types::Field]
  # @rbs return: Array[String]
  def aliases(fields) = fields.filter_map { |field| enum(field) }

  # @rbs fields: Array[Skyward::Core::Types::Field]
  # @rbs return: Array[String]
  def readers(fields) = fields.map { |field| "attr_reader #{field.name}: #{written(field)}" }

  # @rbs fields: Array[Skyward::Core::Types::Field]
  # @rbs optional: ^(Skyward::Core::Types::Field) -> bool
  # @rbs return: String
  def keywords(fields, optional: ->(field) { !Skyward::Core::Types.required?(field.type, field.default) })
    fields.map { |field| "#{'?' if optional.call(field)}#{field.name}: #{written(field)}" }.join(', ')
  end

  # @rbs fields: Array[Skyward::Core::Types::Field]
  # @rbs return: String
  def record(fields)
    pairs = fields.map { |field| "#{field.name}: #{written(field)}" }
    "def to_h: () -> { #{pairs.join(', ')} }"
  end

  # @rbs fields: Array[Skyward::Core::Types::Field]
  # @rbs return: String
  def changes(fields) = keywords(fields, optional: ->(_) { true })

  private

  # Steep asks an app's file for every method of a class whose members are all in one declaration, and can't see
  # the ones Data defines, so a data class has two:
  # https://github.com/soutaro/steep/blob/v2.1.0/lib/steep/type_construction.rb#L4788
  # @rbs return: Array[Skyward::Core::Signatures::Declaration]
  def data_classes
    Data.subclasses.grep(Skyward::Core::Types::DataClass).flat_map do |klass|
      data = klass #: Class & Skyward::Core::Types::DataClass
      fields = data.fields
      named = aliases(fields.reject { |field| field.name == :partial })
      [named + readers(fields), data_methods(fields)].map do |body|
        Skyward::Core::Signatures::Declaration.new(klass: data, body:)
      end
    end
  end

  # @rbs fields: Array[Skyward::Core::Types::Field]
  # @rbs return: Array[String]
  def data_methods(fields)
    names = fields.map(&:name)
    members = "[ #{names.map(&:inspect).join(', ')} ]"
    replaceable = {
      with: "def with: (#{changes(fields)}) -> self",
      to_h: record(fields),
      members: "def members: () -> #{members}"
    }
    [
      "type partial = { #{changes(fields)} }",
      "def self.new: (#{keywords(fields)}) -> instance",
      'def self.partial: () -> ::Skyward::Core::Types::Partial',
      "def self.members: () -> #{members}",
      *replaceable.except(*names).values
    ]
  end

  # @rbs klass: Class
  # @rbs directory: String
  # @rbs return: bool
  def own?(klass, directory)
    name = klass.name.to_s
    return false unless name.start_with?(/\p{Upper}/)
    return false unless Object.const_defined?(name) && Object.const_get(name).equal?(klass)

    location = Object.const_source_location(name) #: [String, Integer]
    Skyward::Core::Signatures::Inline.source?(directory, location.first)
  end

  # @rbs klass: Class
  # @rbs return: Array[Module]
  def parents(klass)
    *namespaces, _ = klass.name.to_s.split('::')
    namespaces.each_index.map { |index| Object.const_get(namespaces.take(index + 1).join('::')) }
  end

  # @rbs parent: Module
  # @rbs return: String
  def keyword(parent) = parent.is_a?(Class) ? 'class' : 'module'

  # @rbs keyword: String
  # @rbs name: String
  # @rbs body: Array[String]
  # @rbs return: String
  def block(keyword, name, body) = ["#{keyword} #{name}\n", *body.map { |line| "  #{line}\n" }, "end\n"].join

  # @rbs classes: Array[Class]
  # @rbs return: Array[String]
  def picks(classes)
    overloads = classes.grep(Skyward::Core::Types::Shape).filter_map do |klass|
      shape = klass #: Class & Skyward::Core::Types::Shape
      names = shape.fields.map { |field| field.name.inspect }
      "(singleton(::#{klass.name}) source, *(#{names.join(' | ')}) names) -> void" unless names.empty?
    end
    return [] if overloads.empty?

    [block(
      'class',
      Skyward::Core::Types::DataBuilder.to_s,
      ["def pick: #{[*overloads, '...'].join("\n          | ")}"]
    )]
  end

  # @rbs field: Skyward::Core::Types::Field
  # @rbs return: String?
  def enum(field)
    present = Skyward::Core::Types.present(field.type)
    values = present.is_a?(Skyward::Core::Types::ArrayOf) ? present.type : present
    return unless values.is_a?(Skyward::Core::Types::Enum)

    Skyward::Core::Signatures.parseable("type #{field.name} = #{Skyward::Core::Types.written(values)}")
  end

  # @rbs field: Skyward::Core::Types::Field
  # @rbs return: String
  def written(field) = Skyward::Core::Types.written(field.type, root: '::')
end
