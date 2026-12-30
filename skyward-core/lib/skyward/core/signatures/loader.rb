# frozen_string_literal: true

require 'digest'
require 'rbs'
require 'weakref'

class Skyward::Core::Signatures::Loader
  # @rbs @gems: Array[String]
  # @rbs @key: Hash[String, String]?
  # @rbs @builder: _WeakBuilder?

  # @rbs return: void
  def initialize
    @gems = []
  end

  # @rbs path: String
  # @rbs return: void
  def register(path)
    @gems |= [File.expand_path(path)]
  end

  # @rbs directory: String
  # @rbs return: RBS::DefinitionBuilder
  def load(directory)
    files = [own_files(File.expand_path(directory)), *@gems.map { |root| Dir.glob("#{root}/**/*.rbs").sort }].flatten
    key = files.to_h { |file| [file, Digest::SHA256.file(file).hexdigest] }
    kept = @builder
    return kept.__getobj__ if kept && key == @key && kept.weakref_alive?

    loader = RBS::EnvironmentLoader.new
    files.each { |file| loader.add(path: Pathname(file)) }
    %w[date time bigdecimal].each { |library| loader.add(library:, version: nil) }
    env = RBS::Environment.from_loader(loader).resolve_type_names
    env.validate_type_params
    builder = RBS::DefinitionBuilder.new(env:)
    @key = key
    @builder = WeakRef.new(builder)
    builder
  rescue RBS::ParsingError => e
    raise Skyward::Core::BootError, failure("Syntax error: #{e.error_message}.", [e.location])
  rescue RBS::DuplicatedDeclarationError => e
    names = e.decls.filter_map { |decl| name_location(decl) }
    raise Skyward::Core::BootError, failure("#{e.name.to_s.delete_prefix('::')} is declared twice.", names)
  rescue RBS::GenericParameterMismatchError => e
    location = e.decl.location #: RBS::Location[untyped, untyped]
    message = e.message.delete_prefix("#{RBS::Location.to_string(location)}: ")
    name = location[:name] #: RBS::Location[untyped, untyped]
    raise Skyward::Core::BootError, failure(message, [name])
  end

  private

  # @rbs directory: String
  # @rbs return: Array[String]
  def own_files(directory)
    generated = File.basename(Skyward::Core::Signatures::GENERATED)
    Dir.glob("#{directory}/**/*.rbs") - [File.join(directory, generated, Skyward::Core::Signatures::FILE)]
  end

  # @rbs decl: RBS::DuplicatedDeclarationError::declaration
  # @rbs return: RBS::Location[untyped, untyped]?
  def name_location(decl)
    location = decl.location #: RBS::Location[untyped, untyped]
    case decl
    when RBS::AST::Declarations::ClassAlias, RBS::AST::Declarations::ModuleAlias then location[:new_name]
    else location[:name]
    end
  end

  # @rbs message: String
  # @rbs locations: Array[RBS::Location[untyped, untyped]]
  # @rbs return: String
  def failure(message, locations)
    spots = locations.map { |location| Skyward::Core::Diagnostics::Spots.rbs(location) }
    ["Can't load the RBS signatures: #{message}", Skyward::Core::Diagnostics::Excerpt.render(spots)].compact.join("\n\n")
  end
end
