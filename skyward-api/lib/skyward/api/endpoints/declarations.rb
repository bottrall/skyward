# frozen_string_literal: true

# @rbs module-self Class
module Skyward::API::Endpoints::Declarations
  include Skyward::Core::Types::Words

  Contract = Data.define(
    :returns, #: Skyward::API::Endpoints::returns
    :query, #: Class?
    :body, #: Skyward::Core::Types::spec?
    :or, #: Skyward::API::Endpoints::others?
    :summary, #: String?
    :description #: String?
  )

  # @rbs @routes: Array[Skyward::API::Endpoints::Route]?
  # @rbs @pending: Array[Skyward::API::Endpoints::Route]?
  # @rbs @hooks: Array[Skyward::API::Endpoints::Hook]?
  # @rbs @class_description: String?

  # @rbs return: Array[Skyward::API::Endpoints::Route]
  def routes = @routes || parent_declarations&.routes || []

  # @rbs return: Array[Skyward::API::Endpoints::Route]
  def pending_routes = @pending || []

  # @rbs return: Array[Skyward::API::Endpoints::Route]
  def methodless_routes = parent_declarations&.methodless_routes.to_a + pending_routes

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

  # @rbs skip
  def get(...) = declare(:get, ...)

  # @rbs skip
  def post(...) = declare(:post, ...)

  # @rbs skip
  def put(...) = declare(:put, ...)

  # @rbs skip
  def patch(...) = declare(:patch, ...)

  # @rbs skip
  def delete(...) = declare(:delete, ...)

  # @rbs type: Skyward::Core::Types::spec
  # @rbs return: Skyward::API::Routing::Router::Created
  def created(type) = Skyward::API::Routing::Router::Created.new(type: Skyward::Core::Types.read(type))

  # @rbs type: Skyward::Core::Types::spec
  # @rbs return: Skyward::API::Routing::Router::Events
  def stream_events(type) = Skyward::API::Routing::Router::Events.new(type: Skyward::Core::Types.read(type))

  private

  # @rbs name: Symbol
  # @rbs return: void
  def method_added(name)
    super
    routes = pending_routes
    return if routes.empty?

    original = instance_method(name).original_name
    unless original == name
      route = routes.fetch(0)
      refuse(route.verb, route.path, "`#{name}` is an alias. Put the route above `def #{original}` instead")
    end

    @pending = nil
    @routes = (self.routes + routes.map { |route| route.with(to: name) }).freeze
  end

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
  # @rbs returns: Skyward::API::Endpoints::returns
  # @rbs **: untyped
  # @rbs return: void
  def declare(verb, path, returns:, **)
    contract = Contract.new(returns:, query: nil, body: nil, or: nil, summary: nil, description: nil).with(**)
    fields = fields(contract.query)
    problem = unroutable(path) || uncarried(fields) || unsummarised(contract.summary)
    refuse(verb, path, problem) if problem

    locations = caller_locations(2, 1) #: Array[Thread::Backtrace::Location]
    declared_at = locations.fetch(0)
    file = declared_at.path #: String
    route = Skyward::API::Endpoints::Route.new(
      verb:,
      path: path.dup.freeze,
      to: nil,
      query: fields,
      body: (Skyward::Core::Types.read(contract.body) unless contract.body.nil?),
      returns: Skyward::API::Endpoints::Answers.read(contract.returns, contract.or),
      summary: contract.summary.dup.freeze,
      description: contract.description.dup.freeze,
      file:,
      line: declared_at.lineno
    )
    @pending = [*pending_routes, route].freeze
  rescue Skyward::Core::Types::Invalid => e
    refuse(verb, path, e.message)
  end

  # @rbs verb: Symbol
  # @rbs path: untyped
  # @rbs problem: String
  # @rbs return: bot
  def refuse(verb, path, problem) = raise(ArgumentError, "#{self} #{verb.upcase} #{path.inspect}: #{problem}")

  # @rbs query: untyped
  # @rbs return: Array[Skyward::Core::Types::Field]
  def fields(query)
    none = [] #: Array[Skyward::Core::Types::Field]
    return none.freeze if query.nil?
    return query.fields if query.is_a?(Skyward::Core::Types::Shape)

    raise Skyward::Core::Types::Invalid,
          "query: takes a Skyward.data class, whose fields are the query's, not #{query.inspect}"
  end

  # @rbs path: untyped
  # @rbs return: String?
  def unroutable(path)
    return 'the path must be a String that starts with /' unless path.is_a?(String) && path.start_with?('/')

    names = path.split('/').filter_map { |segment| segment.delete_prefix(':') if segment.start_with?(':') }
    invalid = names.find { |name| !Skyward::Core::Types::Fields::NAME.match?(name) }
    "path parameter #{invalid.inspect} isn't a valid keyword name" if invalid
  end

  # @rbs fields: Array[Skyward::Core::Types::Field]
  # @rbs return: String?
  def uncarried(fields)
    field = fields.find { |candidate| !carried?(item(Skyward::Core::Types.present(candidate.type))) }
    return unless field

    "a query string can't carry #{field.name}, which is #{Skyward::Core::Types.written(field.type)}. " \
      'Use a type such as :string, an enum or a list of one of them, or take it in body:'
  end

  # @rbs type: Skyward::Core::Types::t
  # @rbs return: Skyward::Core::Types::t
  def item(type) = type.is_a?(Skyward::Core::Types::ArrayOf) ? type.type : type

  # @rbs type: Skyward::Core::Types::t
  # @rbs return: bool
  def carried?(type)
    case type
    when Skyward::Core::Types::Scalar then type.name != :json
    when Skyward::Core::Types::Enum then true
    when Skyward::Core::Types::Union then type.types.all? { |member| carried?(member) }
    else false
    end
  end

  # @rbs summary: String?
  # @rbs return: String?
  def unsummarised(summary)
    'summary: has a line break, but a summary is one line. Put the rest in description:' if summary&.match?(/\R/)
  end
end
