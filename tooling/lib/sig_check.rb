# frozen_string_literal: true

require 'rbs'

module SigCheck
  extend self

  TAG = /\A@rbs (?<prefix>\*{0,2}|&)(?<name>\w+):\s*(?<type>.+?)\s*(?:--.*)?\z/

  # @rbs files: Hash[String, String]
  # @rbs return: Array[String]
  def reopened_data_classes(files)
    files.flat_map { |path, content| declarations(parse(path, content)) }
         .group_by(&:first)
         .flat_map { |name, named| reopens(name, named.map(&:last)) }
  end

  # @rbs files: Hash[String, String]
  # @rbs return: Array[String]
  def untyped_tagged_parameters(files)
    files.flat_map do |path, content|
      declarations(parse(path, content)).flat_map do |owner, declaration|
        declaration.members.grep(RBS::AST::Members::MethodDefinition).flat_map { |method| untyped_tags(owner, method) }
      end
    end
  end

  # @rbs loader: RBS::EnvironmentLoader
  # @rbs shipped_directories: Array[String]
  # @rbs return: Array[String]
  def shipped_errors(loader, shipped_directories)
    shipped_directories.each { |directory| loader.add(path: Pathname(directory)) }
    env = RBS::Environment.from_loader(loader).resolve_type_names
    shipped = shipped_directories.map { |directory| "#{File.expand_path(directory)}/" }
    validation_errors(env).filter_map { |error| error.message if shipped?(error, shipped) }.uniq
  end

  private

  # @rbs env: RBS::Environment
  # @rbs return: Array[RBS::BaseError]
  def validation_errors(env)
    builder = RBS::DefinitionBuilder.new(env:)
    validator = RBS::Validator.new(env:)
    builds = env.class_decls.keys.flat_map { |name| [[:build_instance, name], [:build_singleton, name]] } +
             env.interface_decls.keys.map { |name| [:build_interface, name] }
    types = (env.type_alias_decls.values + env.constant_decls.values).map { |entry| entry.decl.type }
    builds.flat_map { |build, name| definition_errors(validator) { builder.public_send(build, name) } } +
      types.flat_map { |type| type_errors(validator, type) }
  end

  # @rbs validator: RBS::Validator
  # @rbs &: () -> RBS::Definition
  # @rbs return: Array[RBS::BaseError]
  def definition_errors(validator)
    yield.each_type.flat_map { |type| type_errors(validator, type) }
  rescue RBS::BaseError => e
    [e]
  end

  # @rbs validator: RBS::Validator
  # @rbs type: RBS::Types::t
  # @rbs return: Array[RBS::BaseError]
  def type_errors(validator, type)
    validator.validate_type(type, context: nil)
    []
  rescue RBS::BaseError => e
    [e]
  end

  # @rbs error: RBS::BaseError
  # @rbs shipped: Array[String]
  # @rbs return: bool
  def shipped?(error, shipped)
    path = File.expand_path(error.location.buffer.name.to_s)
    shipped.any? { |root| path.start_with?(root) }
  end

  # @rbs path: String
  # @rbs content: String
  # @rbs return: Array[RBS::AST::Declarations::t]
  def parse(path, content)
    RBS::Parser.parse_signature(RBS::Buffer.new(name: path, content:)).last
  end

  # @rbs decls: Array[untyped]
  # @rbs namespace: RBS::Namespace
  # @rbs return: Array[[RBS::TypeName, RBS::AST::Declarations::Class | RBS::AST::Declarations::Module]]
  def declarations(decls, namespace = RBS::Namespace.empty)
    decls.flat_map do |decl|
      case decl
      when RBS::AST::Declarations::Class, RBS::AST::Declarations::Module
        name = decl.name.with_prefix(namespace).relative!
        [[name, decl], *declarations(decl.members, name.to_namespace)]
      else
        []
      end
    end
  end

  # @rbs name: RBS::TypeName
  # @rbs decls: Array[RBS::AST::Declarations::Class | RBS::AST::Declarations::Module]
  # @rbs return: Array[String]
  def reopens(name, decls)
    data_class = decls.find { |decl| data_class?(decl) }
    return [] unless data_class

    decls.reject { |decl| decl.equal?(data_class) }.map do |decl|
      "#{location(decl)}: declares #{name} again, but #{location(data_class)} declares it `< Data`. " \
        "Steep can't see what a reopened `Data.define` record adds: use a plain class instead, frozen when " \
        'nothing changes, with typed readers and a typed `initialize`.'
    end
  end

  # @rbs decl: RBS::AST::Declarations::Class | RBS::AST::Declarations::Module
  # @rbs return: bool
  def data_class?(decl)
    decl.is_a?(RBS::AST::Declarations::Class) && decl.super_class&.name&.absolute! == RBS::TypeName.parse('::Data')
  end

  # @rbs owner: RBS::TypeName
  # @rbs method: RBS::AST::Members::MethodDefinition
  # @rbs return: Array[String]
  def untyped_tags(owner, method)
    untyped = method.overloads.flat_map { |overload| untyped_parameters(overload.method_type) }.to_h
    names = method.overloads.flat_map { |overload| parameters(overload.method_type.type) }.map(&:first)
    typed_tags(method.comment).filter_map do |tag|
      name = tag[:name].to_sym
      prefix = untyped[tag[:prefix] == '&' || (tag[:prefix].empty? && !names.include?(name)) ? :& : name]
      next unless prefix
      next if prefix == '&' && block_as_tagged?(method, tag)

      "#{location(method)}: #{owner}#{method.kind == :instance ? '#' : '.'}#{method.name} has " \
        "`# @rbs #{tag[:prefix]}#{tag[:name]}: #{tag[:type]}`, but rbs-inline generated `#{tag[:name]}` as " \
        "`untyped`. #{advice(tag, prefix)}"
    end
  end

  # @rbs comment: RBS::AST::Comment?
  # @rbs return: Array[MatchData]
  def typed_tags(comment)
    return [] unless comment

    tags = comment.string.each_line(chomp: true).filter_map { |line| TAG.match(line) }
    tags.reject { |tag| tag[:type] == 'untyped' || tag[:name] == 'return' }
  end

  # @rbs method: RBS::AST::Members::MethodDefinition
  # @rbs tag: MatchData
  # @rbs return: bool
  def block_as_tagged?(method, tag)
    tagged = RBS::Parser.parse_method_type(tag[:type].delete_prefix('?')).type
    method.overloads.filter_map { |overload| overload.method_type.block }.any? { |block| block.type == tagged }
  rescue RBS::ParsingError
    false
  end

  # @rbs method_type: RBS::MethodType
  # @rbs return: Array[[Symbol, String]]
  def untyped_parameters(method_type)
    block = method_type.block
    untyped_block = block && block.type.is_a?(RBS::Types::UntypedFunction) ? [[:&, '&']] : []
    function_parameters(method_type.type) + untyped_block
  end

  # @rbs function: RBS::Types::function
  # @rbs return: Array[[Symbol, String]]
  def function_parameters(function)
    parameters(function).filter_map { |name, prefix, param| [name, prefix] if param.type.is_a?(RBS::Types::Bases::Any) }
  end

  # @rbs function: RBS::Types::function
  # @rbs return: Array[[Symbol, String, RBS::Types::Function::Param]]
  def parameters(function)
    return [] if function.is_a?(RBS::Types::UntypedFunction)

    positionals = function.required_positionals + function.optional_positionals + function.trailing_positionals
    keywords = function.required_keywords.merge(function.optional_keywords)
    rests = { '*' => function.rest_positionals, '**' => function.rest_keywords }
    positionals.map { |param| [param.name, '', param] } +
      keywords.map { |name, param| [name, '', param] } +
      rests.filter_map { |prefix, param| [param.name, prefix, param] if param }
  end

  # @rbs tag: MatchData
  # @rbs prefix: String
  # @rbs return: String
  def advice(tag, prefix)
    if tag[:prefix] != prefix
      "Write the tag as `# @rbs #{prefix}#{tag[:name]}: #{tag[:type]}`."
    elsif tag[:name].start_with?('_')
      'rbs-inline ignores a tag whose name starts with `_`: give the method the whole-method form, ' \
        '`# @rbs (String _name) -> void`.'
    elsif !valid_type?(tag)
      "`#{tag[:type]}` isn't valid RBS: fix the type."
    else
      "rbs-inline reads `#{tag[:name]}` in a tag as a keyword: rename the parameter."
    end
  end

  # @rbs tag: MatchData
  # @rbs return: bool
  def valid_type?(tag)
    if tag[:prefix] == '&'
      RBS::Parser.parse_method_type(tag[:type].delete_prefix('?'))
    else
      RBS::Parser.parse_type(tag[:type])
    end
    true
  rescue RBS::ParsingError
    false
  end

  # @rbs node: untyped
  # @rbs return: String
  def location(node)
    "#{node.location.buffer.name}:#{node.location.start_line}"
  end
end
