# frozen_string_literal: true

require 'rbs'

module Skyward::Core::Signatures::Undeclared
  extend self

  # @rbs files: Hash[String, String]
  # @rbs declared: Array[String]
  # @rbs own: Array[String]
  # @rbs return: Hash[String, String]
  def files(files, declared, own)
    reopened = own.flat_map { |text| members(text) }.filter_map { |name, member| name if parent?(member) }
    names = declared.flat_map { |text| members(text).map(&:first) } + reopened
    files.transform_values { |text| without(text, names) }
  end

  # @rbs declared: String
  # @rbs own: Array[String]
  # @rbs return: String
  def unaliased(declared, own)
    aliases = own.flat_map { |text| members(text) }
                 .filter_map { |name, member| name if member.is_a?(RBS::AST::Declarations::TypeAlias) }
    without(declared, aliases)
  end

  private

  # @rbs text: String
  # @rbs names: Array[String]
  # @rbs return: String
  def without(text, names)
    dropped = members(text).filter_map { |name, member| member if !parent?(member) && names.include?(name) }
    lines = dropped.flat_map { |member| lines(member) }
    text.lines.reject.with_index(1) { |_, line| lines.include?(line) }.join
  end

  # @rbs member: untyped
  # @rbs return: Array[Integer]
  def lines(member)
    location = member.location
    first = member.comment&.location&.start_line || location.start_line
    (first..location.end_line).to_a
  end

  # @rbs text: String
  # @rbs return: Array[[String, untyped]]
  def members(text) = named(RBS::Parser.parse_signature(text).last, '')

  # @rbs members: Array[untyped]
  # @rbs namespace: String
  # @rbs return: Array[[String, untyped]]
  def named(members, namespace)
    members.flat_map do |member|
      name = name(member, namespace)
      none = [] #: Array[[String, untyped]]
      next none unless name

      nested = parent?(member) ? named(member.members, "#{name}::") : none
      [[name, member], *nested]
    end
  end

  # @rbs member: untyped
  # @rbs namespace: String
  # @rbs return: String?
  def name(member, namespace)
    case member
    when RBS::AST::Declarations::Class, RBS::AST::Declarations::Module, RBS::AST::Declarations::Constant,
         RBS::AST::Declarations::TypeAlias
      "#{namespace}#{member.name.relative!}"
    when RBS::AST::Members::MethodDefinition, RBS::AST::Members::AttrReader, RBS::AST::Members::AttrAccessor
      method_name(member, member.name, namespace)
    when RBS::AST::Members::Alias then method_name(member, member.new_name, namespace)
    end
  end

  # @rbs member: untyped
  # @rbs name: Symbol
  # @rbs namespace: String
  # @rbs return: String
  def method_name(member, name, namespace)
    "#{namespace.delete_suffix('::')}#{member.kind == :singleton ? '.' : '#'}#{name}"
  end

  # @rbs member: untyped
  # @rbs return: bool
  def parent?(member)
    member.is_a?(RBS::AST::Declarations::Class) || member.is_a?(RBS::AST::Declarations::Module)
  end
end
