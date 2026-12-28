# frozen_string_literal: true

require 'rbs'

class Skyward::Core::Signatures::Lookup
  # @rbs @directory: String
  # @rbs @load: ^(String) -> RBS::DefinitionBuilder
  # @rbs @builder: RBS::DefinitionBuilder?

  # @rbs directory: String
  # @rbs load: ^(String) -> RBS::DefinitionBuilder
  # @rbs return: void
  def initialize(directory, load: ->(directory) { Skyward::Core::Signatures::LOADER.load(directory) })
    @directory = directory
    @load = load
  end

  # @rbs owner: Module
  # @rbs name: Symbol
  # @rbs return: RBS::Types::function?
  def function(owner, name)
    owner_name = owner.name #: String?
    return unless owner_name

    builder = @builder ||= @load.call(@directory)
    type_name = RBS::TypeName.parse("::#{owner_name}")
    return unless builder.env.module_name?(type_name)

    function = declared(builder.method_builder.build_instance(type_name).methods, name)
    function&.map_type do |type|
      expanded(type, builder, []).map_type_name { |named, _, _| rooted(named, owner) }
    end
  rescue RBS::DefinitionError => e
    raise Skyward::Core::BootError, "Can't read the RBS signatures: #{e.message}"
  end

  private

  # @rbs methods: Hash[Symbol, RBS::DefinitionBuilder::MethodBuilder::Methods::Definition]
  # @rbs name: Symbol
  # @rbs return: RBS::Types::function?
  def declared(methods, name)
    definition = methods[name]
    member = (definition.originals + definition.overloads).first if definition
    case member
    when RBS::AST::Members::MethodDefinition then member.overloads.fetch(0).method_type.type
    when RBS::AST::Members::Alias then declared(methods.except(name), member.old_name)
    when RBS::AST::Members::AttrReader, RBS::AST::Members::AttrAccessor then RBS::Types::Function.empty(member.type)
    end
  end

  # @rbs type: RBS::Types::t
  # @rbs builder: RBS::DefinitionBuilder
  # @rbs seen: Array[RBS::TypeName]
  # @rbs return: RBS::Types::t
  def expanded(type, builder, seen)
    case type
    when RBS::Types::Alias
      name = type.name
      return type if seen.include?(name) || !builder.env.type_alias_name?(name)

      expanded(builder.expand_alias2(name, type.args), builder, [*seen, name])
    when RBS::Types::Union, RBS::Types::Optional then type.map_type { |member| expanded(member, builder, seen) }
    else type
    end
  end

  # @rbs type_name: RBS::TypeName
  # @rbs owner: Module
  # @rbs return: RBS::TypeName
  def rooted(type_name, owner)
    return type_name if type_name.absolute?
    return constant(type_name, owner) if type_name.class?
    return type_name if type_name.namespace.empty?

    RBS::TypeName[constant(type_name.namespace.to_type_name, owner).to_namespace, type_name.name]
  end

  # @rbs type_name: RBS::TypeName
  # @rbs owner: Module
  # @rbs return: RBS::TypeName
  def constant(type_name, owner)
    namespaces = owner.name.to_s.split('::')
    scopes = namespaces.size.downto(0).map { |size| [*namespaces.take(size), type_name].join('::') }
    found = scopes.find { |name| Object.const_defined?(name) }
    found ? RBS::TypeName.parse("::#{Object.const_get(found).name}") : type_name
  end
end
