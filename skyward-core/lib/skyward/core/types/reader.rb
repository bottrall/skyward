# frozen_string_literal: true

class Skyward::Core::Types::Reader
  # @rbs @builder: RBS::DefinitionBuilder
  # @rbs @refinements: Hash[String, Symbol]

  SCALARS = {
    '::Integer' => :integer,
    '::Float' => :float,
    '::String' => :string,
    '::Date' => :date,
    '::Time' => :time,
    '::BigDecimal' => :decimal
  }.freeze #: Hash[String, Skyward::Core::Types::scalar]

  NIL_LITERAL = Skyward::Core::Types::Literal.new(value: nil) #: Skyward::Core::Types::Literal

  # @rbs builder: RBS::DefinitionBuilder
  # @rbs refinements: Hash[String, Symbol]
  # @rbs return: void
  def initialize(builder, refinements: {})
    @builder = builder
    @refinements = refinements
  end

  # @rbs type: RBS::Types::t
  # @rbs return: Skyward::Core::Types::result
  def read(type) = read_within(type, [])

  # @rbs klass: Module
  # @rbs return: RBS::TypeName?
  def type_name(klass)
    return if klass.name.to_s.empty?

    type_name = RBS::TypeName.parse("::#{klass.name}")
    type_name if @builder.env.class_decl?(type_name)
  end

  # @rbs type_name: RBS::TypeName
  # @rbs method_name: Symbol
  # @rbs return: RBS::MethodType?
  def method_type(type_name, method_name)
    method_type = @builder.build_instance(type_name).methods[method_name]&.method_types&.first
    method_type&.each_type { |type| @builder.validate_type_presence(type) }
    method_type
  rescue RBS::DefinitionError => e
    raise Skyward::Core::BootError, definition_failure(e)
  end

  private

  # @rbs error: RBS::DefinitionError
  # @rbs return: String
  def definition_failure(error)
    location =
      case error
      when RBS::InvalidTypeApplicationError, RBS::RecursiveAncestorError, RBS::NoTypeFoundError,
           RBS::NoSuperclassFoundError, RBS::NoSelfTypeFoundError, RBS::NoMixinFoundError,
           RBS::DuplicatedMethodDefinitionError, RBS::DuplicatedInterfaceMethodDefinitionError,
           RBS::VariableDuplicationError, RBS::UnknownMethodAliasError, RBS::InvalidOverloadMethodError,
           RBS::InvalidVarianceAnnotationError, RBS::RecursiveAliasDefinitionError, RBS::MixinClassError,
           RBS::InheritModuleError, RBS::TypeParamDefaultReferenceError
        error.location
      end
    case location
    when RBS::Location
      message = error.message.delete_prefix("#{RBS::Location.to_string(location)}: ")
      suggestion = closest(error.type_name) if error.is_a?(RBS::NoTypeFoundError)
      explain("Can't read the RBS signatures: #{message}", location, suggestion)
    else "Can't read the RBS signatures: #{error.message}"
    end
  end

  # @rbs message: String
  # @rbs location: RBS::Location[untyped, untyped]
  # @rbs suggestion: String?
  # @rbs return: String
  def explain(message, location, suggestion = nil)
    spots = [Skyward::Core::Diagnostics::Spots.rbs(location)]
    hint = "Did you mean #{suggestion}?" if suggestion
    [[message, Skyward::Core::Diagnostics::Excerpt.render(spots)].compact.join("\n\n"), hint].compact.join("\n")
  end

  # @rbs type_name: RBS::TypeName
  # @rbs return: String?
  def closest(type_name)
    env = @builder.env
    names = env.class_decls.keys + env.class_alias_decls.keys + env.interface_decls.keys + env.type_alias_decls.keys
    declared = names.filter_map { |name| written(name) if name.kind == type_name.kind }
    Skyward::Core::Diagnostics::Suggestion.closest(written(type_name), declared)
  end

  # @rbs type: RBS::Types::t
  # @rbs path: Array[String]
  # @rbs return: Skyward::Core::Types::result
  def read_within(type, path)
    case type
    when RBS::Types::Bases::Bool then Skyward::Core::Types::Scalar.new(name: :bool)
    when RBS::Types::Bases::Any then Skyward::Core::Types::Scalar.new(name: :untyped)
    when RBS::Types::Bases::Nil then NIL_LITERAL
    when RBS::Types::Literal then literal(type.literal)
    when RBS::Types::Optional
      all_readable([read_within(type.type, path), NIL_LITERAL]) { |members| union(members) }
    when RBS::Types::Union
      all_readable(type.types.map { |member| read_within(member, path) }) { |members| union(members) }
    when RBS::Types::Alias then alias_type(type, path)
    when RBS::Types::Record then record(type, path)
    when RBS::Types::ClassInstance then instance(type, path)
    when RBS::Types::Tuple then unreadable(type, 'Array[T], or a record')
    else unreadable(type)
    end
  end

  # @rbs value: RBS::Types::Literal::literal
  # @rbs return: Skyward::Core::Types::t
  def literal(value)
    case value
    when Symbol then Skyward::Core::Types::Enum.new(symbols: [value])
    else Skyward::Core::Types::Literal.new(value:)
    end
  end

  # @rbs types: Array[Skyward::Core::Types::t]
  # @rbs return: Skyward::Core::Types::t
  def union(types)
    members = types.flat_map { |type| flatten(type) }.uniq
    enums = members.filter_map { |member| member.is_a?(Skyward::Core::Types::Enum) ? member : nil }
    if members.size == 1 then members.fetch(0)
    elsif members.include?(NIL_LITERAL) then Skyward::Core::Types::Nullable.new(type: union(members - [NIL_LITERAL]))
    elsif enums.size == members.size then Skyward::Core::Types::Enum.new(symbols: enums.flat_map(&:symbols).uniq)
    else Skyward::Core::Types::Union.new(types: members)
    end
  end

  # @rbs type: Skyward::Core::Types::t
  # @rbs return: Array[Skyward::Core::Types::t]
  def flatten(type)
    case type
    when Skyward::Core::Types::Union then type.types
    when Skyward::Core::Types::Nullable then [type.type, NIL_LITERAL]
    else [type]
    end
  end

  # @rbs type: RBS::Types::Alias
  # @rbs path: Array[String]
  # @rbs return: Skyward::Core::Types::result
  def alias_type(type, path)
    expanded = read_within(@builder.expand_alias2(type.name, type.args), enter(written(type), path))
    as = @refinements.fetch(type.name.to_s, nil)
    return expanded unless as

    case expanded
    when Skyward::Core::Types::Unreadable then expanded
    else Skyward::Core::Types::Refined.new(type: expanded, as:)
    end
  end

  # @rbs type: RBS::Types::Record
  # @rbs path: Array[String]
  # @rbs return: Skyward::Core::Types::result
  def record(type, path)
    keys = type.all_fields.map { |key, (_, required)| [key.to_s.to_sym, required] } #: Array[[Symbol, bool]]
    results = type.all_fields.values.map { |(field_type, _)| read_within(field_type, path) }
    all_readable(results) { |types| Skyward::Core::Types::Record.new(fields: fields(keys, types)) }
  end

  # @rbs type: RBS::Types::ClassInstance
  # @rbs path: Array[String]
  # @rbs return: Skyward::Core::Types::result
  def instance(type, path)
    name = type.name.to_s
    scalar = SCALARS.fetch(name, nil)
    if scalar then Skyward::Core::Types::Scalar.new(name: scalar)
    elsif name == '::Array' && type.args.size != 1 then unreadable(type, 'Array[T]')
    elsif name == '::Array'
      all_readable(type.args.map { |arg| read_within(arg, path) }) do |items|
        Skyward::Core::Types::ArrayOf.new(type: items.fetch(0))
      end
    elsif name == '::Hash' then hash_of(type, path)
    else named(type, path)
    end
  end

  # @rbs type: RBS::Types::ClassInstance
  # @rbs path: Array[String]
  # @rbs return: Skyward::Core::Types::result
  def hash_of(type, path)
    key, *values = type.args.map { |arg| read_within(arg, path) }
    unless key == Skyward::Core::Types::Scalar.new(name: :string) && values.size == 1
      return unreadable(type, 'Hash[String, T] (only String keys are supported)')
    end

    all_readable(values) { |read| Skyward::Core::Types::HashOf.new(type: read.fetch(0)) }
  end

  # @rbs type: RBS::Types::ClassInstance
  # @rbs path: Array[String]
  # @rbs return: Skyward::Core::Types::result
  def named(type, path)
    readers = public_readers(type.name)
    if readers.empty?
      suggestion = closest(type.name) unless @builder.env.module_name?(type.name)
      return unreadable(type, suggestion:)
    end

    name = written(type.name)
    klass = ruby_class(type.name)
    within = enter(name, path)
    keys = readers.map { |reader| [reader.name, true] } #: Array[[Symbol, bool]]
    results = readers.map { |reader| locate(read_within(reader.type, within), "#{name}##{reader.name}") }
    all_readable(results) { |types| Skyward::Core::Types::Named.new(name:, klass:, fields: fields(keys, types)) }
  end

  # @rbs type_name: RBS::TypeName
  # @rbs return: Array[RBS::AST::Members::AttrReader]
  def public_readers(type_name)
    entry = @builder.env.class_entry(type_name, normalized: true)
    return [] unless entry

    entry.each_decl.flat_map do |decl|
      case decl
      when RBS::AST::Declarations::Class then declared_public_readers(decl)
      else []
      end
    end
  end

  # @rbs decl: RBS::AST::Declarations::Class
  # @rbs return: Array[RBS::AST::Members::AttrReader]
  def declared_public_readers(decl)
    sections = decl.members.slice_before do |member|
      member.is_a?(RBS::AST::Members::Public) || member.is_a?(RBS::AST::Members::Private)
    end
    sections.flat_map do |section|
      default = section.first.is_a?(RBS::AST::Members::Private) ? :private : :public
      section.filter_map do |member|
        next unless member.is_a?(RBS::AST::Members::AttrReader) && member.kind == :instance

        member if (member.visibility || default) == :public
      end
    end
  end

  # @rbs type_name: RBS::TypeName
  # @rbs return: Class
  def ruby_class(type_name)
    name = written(type_name)
    found = Object.const_get(name) if Object.const_defined?(name)
    return found if found.is_a?(Class)

    message = "#{name} has an RBS signature, but no Ruby class is loaded with that name"
    entry = @builder.env.class_entry(type_name, normalized: true) #: RBS::Environment::ClassEntry
    location = entry.primary_decl.location #: RBS::Location[untyped, untyped]
    name_location = location[:name] #: RBS::Location[untyped, untyped]
    raise Skyward::Core::BootError, explain(message, name_location)
  end

  # @rbs name: String
  # @rbs path: Array[String]
  # @rbs return: Array[String]
  def enter(name, path)
    return [*path, name] unless path.include?(name)

    cycle = [*path.drop_while { |entered| entered != name }, name]
    raise Skyward::Core::BootError, "Can't read #{name}: it refers to itself through #{cycle.join(' -> ')}"
  end

  # @rbs keys: Array[[Symbol, bool]]
  # @rbs types: Array[Skyward::Core::Types::t]
  # @rbs return: Array[Skyward::Core::Types::Field]
  def fields(keys, types)
    keys.map.with_index do |(name, required), index|
      Skyward::Core::Types::Field.new(name:, type: types.fetch(index), required:)
    end
  end

  # @rbs result: Skyward::Core::Types::result
  # @rbs at: String
  # @rbs return: Skyward::Core::Types::result
  def locate(result, at)
    case result
    when Skyward::Core::Types::Unreadable then result.at ? result : result.with(at:)
    else result
    end
  end

  # @rbs results: Array[Skyward::Core::Types::result]
  # @rbs &: (Array[Skyward::Core::Types::t]) -> Skyward::Core::Types::result
  # @rbs return: Skyward::Core::Types::result
  def all_readable(results)
    unreadable = results.find { |result| result.is_a?(Skyward::Core::Types::Unreadable) }
    return unreadable if unreadable

    readable = results #: Array[Skyward::Core::Types::t]
    yield readable
  end

  # @rbs type: RBS::Types::t
  # @rbs instead: String
  # @rbs suggestion: String?
  # @rbs return: Skyward::Core::Types::Unreadable
  def unreadable(type, instead = 'a record, or a class with public typed attr_readers', suggestion: nil)
    Skyward::Core::Types::Unreadable.new(type: written(type), at: nil, instead:, suggestion:)
  end

  # @rbs name: _ToS
  # @rbs return: String
  def written(name) = name.to_s.gsub(/(?<!\w)::/, '')
end
