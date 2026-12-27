# frozen_string_literal: true

# @rbs module-self Class
module Skyward::API::Endpoints::Declarations
  PARAMETER_NAME = /\A[a-z_]\w*\z/ #: Regexp

  # @rbs @routes: Array[Skyward::API::Endpoints::Route]?
  # @rbs @hooks: Array[Skyward::API::Endpoints::Hook]?
  # @rbs @class_description: String?

  # @rbs return: Array[Skyward::API::Endpoints::Route]
  def routes = @routes || parent_declarations&.routes || []

  # @rbs return: Array[Skyward::API::Endpoints::Hook]
  def hooks = (parent_declarations&.hooks.to_a + @hooks.to_a).freeze

  # @rbs return: String?
  def class_description = @class_description

  # @rbs text: String
  # @rbs return: void
  def description(text)
    raise ArgumentError, "#{self} already has a description" if @class_description

    @class_description = text.dup.freeze
  end

  # @rbs return: void
  def clear_declarations
    @routes = nil
    @hooks = nil
    @class_description = nil
  end

  # @rbs name: Symbol
  # @rbs only: Symbol?
  # @rbs return: void
  def before(name, only: nil)
    problem = hook_problem(name, only)
    raise ArgumentError, "#{self} before #{name.inspect}: #{problem}" if problem

    locations = caller_locations(1, 1) #: Array[Thread::Backtrace::Location]
    declared_at = locations.fetch(0)
    file = declared_at.path #: String
    hook = Skyward::API::Endpoints::Hook.new(name:, only:, file:, line: declared_at.lineno)
    @hooks = [*@hooks.to_a, hook].freeze
  end

  # @rbs path: String
  # @rbs to: Symbol
  # @rbs summary: String?
  # @rbs description: String?
  # @rbs return: void
  def get(path, to:, summary: nil, description: nil)
    declare(:get, path, to, summary, description)
  end

  # @rbs path: String
  # @rbs to: Symbol
  # @rbs summary: String?
  # @rbs description: String?
  # @rbs return: void
  def post(path, to:, summary: nil, description: nil)
    declare(:post, path, to, summary, description)
  end

  # @rbs path: String
  # @rbs to: Symbol
  # @rbs summary: String?
  # @rbs description: String?
  # @rbs return: void
  def put(path, to:, summary: nil, description: nil)
    declare(:put, path, to, summary, description)
  end

  # @rbs path: String
  # @rbs to: Symbol
  # @rbs summary: String?
  # @rbs description: String?
  # @rbs return: void
  def patch(path, to:, summary: nil, description: nil)
    declare(:patch, path, to, summary, description)
  end

  # @rbs path: String
  # @rbs to: Symbol
  # @rbs summary: String?
  # @rbs description: String?
  # @rbs return: void
  def delete(path, to:, summary: nil, description: nil)
    declare(:delete, path, to, summary, description)
  end

  private

  # @rbs return: Skyward::API::Endpoints::Declarations?
  def parent_declarations
    parent = superclass #: top
    case parent
    when Skyward::API::Endpoints::Declarations then parent
    end
  end

  # @rbs name: untyped
  # @rbs only: untyped
  # @rbs return: String?
  def hook_problem(name, only)
    return "the method's name must be a Symbol" unless name.is_a?(Symbol)

    "only: must be a Symbol, got #{only.inspect}" unless only.nil? || only.is_a?(Symbol)
  end

  # @rbs verb: Symbol
  # @rbs path: String
  # @rbs to: Symbol
  # @rbs summary: String?
  # @rbs description: String?
  # @rbs return: void
  def declare(verb, path, to, summary, description)
    problem = problem_with(path, to)
    raise ArgumentError, "#{self} #{verb.upcase} #{path.inspect}: #{problem}" if problem

    locations = caller_locations(2, 1) #: Array[Thread::Backtrace::Location]
    declared_at = locations.fetch(0)
    file = declared_at.path #: String
    route = Skyward::API::Endpoints::Route.new(
      verb:,
      path: path.dup.freeze,
      to:,
      summary: summary.dup.freeze,
      description: description.dup.freeze,
      file:,
      line: declared_at.lineno
    )
    @routes = [*routes, route].freeze
  end

  # @rbs path: untyped
  # @rbs to: untyped
  # @rbs return: String?
  def problem_with(path, to)
    return 'the path must be a String that starts with /' unless path.is_a?(String) && path.start_with?('/')

    names = path.split('/').filter_map { |segment| segment.delete_prefix(':') if segment.start_with?(':') }
    invalid = names.find { |name| !PARAMETER_NAME.match?(name) }
    return "path parameter #{invalid.inspect} isn't a valid keyword name" if invalid

    repeated = names.find { |name| names.count(name) > 1 }
    return "path parameter #{repeated.inspect} is used more than once" if repeated

    "to: must be a Symbol, got #{to.inspect}" unless to.is_a?(Symbol)
  end
end
