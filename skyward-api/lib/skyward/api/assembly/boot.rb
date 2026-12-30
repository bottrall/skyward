# frozen_string_literal: true

module Skyward::API::Assembly::Boot
  extend self

  PATH_TYPE = Skyward::Core::Types::Scalar.new(name: :string) #: Skyward::Core::Types::Scalar

  Booted = Data.define(
    :endpoints, #: Array[Skyward::API::Routing::Router::Endpoint]
    :providers #: Hash[Symbol, Skyward::API::Routing::Router::Provider]
  )

  Place = Data.define(
    :verb, #: String
    :pattern, #: Array[String | Symbol]
    :label #: String
  )

  # @rbs mounts: Array[Skyward::API::Assembly::Builder::Mount]
  # @rbs providers: Hash[Symbol, Skyward::API::_Provider & Object]
  # @rbs lookup: Skyward::Core::Signatures::Lookup
  # @rbs max_body_size: Integer
  # @rbs return: Booted
  def run(mounts, providers:, lookup:, max_body_size:)
    provided = Steps.providers(providers, lookup)
    Booted.new(endpoints: endpoints(mounts, provided, lookup, max_body_size), providers: provided)
  end

  # @rbs route: Skyward::API::Endpoints::Route
  # @rbs pattern: Array[String | Symbol]
  # @rbs return: Array[Skyward::API::Routing::Router::Keyword]
  def keywords(route, pattern = pattern(route.path))
    keyword = Skyward::API::Routing::Router::Keyword
    names = pattern.grep(Symbol) #: Array[Symbol]
    body = route.body
    none = [] #: Array[Skyward::API::Routing::Router::Keyword]
    [
      *names.map { |name| keyword.new(name:, source: :path, type: PATH_TYPE, field: nil) },
      *route.query.map { |field| keyword.new(name: field.name, source: :query, type: field.type, field:) },
      *(body ? [keyword.new(name: :body, source: :body, type: body, field: nil)] : none)
    ]
  end

  private

  # @rbs mounts: Array[Skyward::API::Assembly::Builder::Mount]
  # @rbs providers: Hash[Symbol, Skyward::API::Routing::Router::Provider]
  # @rbs lookup: Skyward::Core::Signatures::Lookup
  # @rbs max_body_size: Integer
  # @rbs return: Array[Skyward::API::Routing::Router::Endpoint]
  def endpoints(mounts, providers, lookup, max_body_size)
    none = [] #: Array[[Skyward::API::Endpoints::Route, Skyward::API::Routing::Router::Endpoint]]
    routed = mounts.reduce(none) do |booted, mount|
      klass = mount.api.class
      unattached = klass.methodless_routes.first
      raise Skyward::Core::BootError, methodless(mount, unattached) if unattached

      hooks = klass.hooks.to_h { |declared| [declared, Steps.hook(mount.api, declared, providers, lookup)] }
      klass.routes.reduce(booted) do |so_far, route|
        before = hooks.filter_map { |declared, hook| hook if [nil, route.to].include?(declared.only) }
        [*so_far, [route, endpoint(mount, route, so_far, providers, before, max_body_size)]]
      end
    end
    routed.map(&:last)
  end

  # @rbs mount: Skyward::API::Assembly::Builder::Mount
  # @rbs route: Skyward::API::Endpoints::Route
  # @rbs return: String
  def methodless(mount, route)
    refusal = Refusals.refused('It has no method. Define its method right below it.', spots: [Refusals.in_path(route)])
    Refusals.explained("#{mount.api.class} (#{route.verb.upcase} #{full_path(mount.at, route.path)})", refusal)
  end

  # @rbs mount: Skyward::API::Assembly::Builder::Mount
  # @rbs route: Skyward::API::Endpoints::Route
  # @rbs built: Array[[Skyward::API::Endpoints::Route, Skyward::API::Routing::Router::Endpoint]]
  # @rbs providers: Hash[Symbol, Skyward::API::Routing::Router::Provider]
  # @rbs hooks: Array[Skyward::API::Routing::Router::Hook]
  # @rbs max_body_size: Integer
  # @rbs return: Skyward::API::Routing::Router::Endpoint
  def endpoint(mount, route, built, providers, hooks, max_body_size)
    api = mount.api
    to = route.to #: Symbol
    place = place(mount, route)
    keywords = keywords(route, place.pattern)
    problem = shadowing(route, place, built) || Handler.problem(api.class, route, keywords, providers.keys)
    raise Skyward::Core::BootError, Refusals.explained(place.label, problem) if problem

    taken = Skyward::API::Endpoints::Keywords.of(api.class.instance_method(to))
    given = (taken & providers.keys).map { |name| providers.fetch(name) }
    Skyward::API::Routing::Router::Endpoint.new(
      verb: place.verb,
      pattern: place.pattern,
      api:,
      to:,
      label: place.label,
      summary: route.summary,
      description: route.description,
      keywords:,
      providers: given,
      hooks:,
      returns: route.returns,
      inputs: Skyward::API::Inputs.new(
        keywords,
        request: taken.include?(:request),
        providers: given,
        hooks:,
        max_body_size:
      ),
      serializer: Skyward::API::Serializer.new(route.returns, label: place.label)
    )
  end

  # @rbs mount: Skyward::API::Assembly::Builder::Mount
  # @rbs route: Skyward::API::Endpoints::Route
  # @rbs return: Place
  def place(mount, route)
    path = full_path(mount.at, route.path)
    verb = route.verb.upcase.name
    Place.new(verb:, pattern: pattern(path), label: "#{mount.api.class}##{route.to} (#{verb} #{path})")
  end

  # @rbs prefix: String
  # @rbs path: String
  # @rbs return: String
  def full_path(prefix, path)
    parts = [prefix, path].map { |part| part.delete_prefix('/').delete_suffix('/') }
    "/#{parts.reject(&:empty?).join('/')}"
  end

  # @rbs path: String
  # @rbs return: Array[String | Symbol]
  def pattern(path)
    path.split('/', -1).map { |segment| segment.start_with?(':') ? segment.delete_prefix(':').to_sym : segment }
  end

  # @rbs route: Skyward::API::Endpoints::Route
  # @rbs place: Place
  # @rbs built: Array[[Skyward::API::Endpoints::Route, Skyward::API::Routing::Router::Endpoint]]
  # @rbs return: Refusals::Refusal?
  def shadowing(route, place, built)
    found = built.find { |_, endpoint| endpoint.verb == place.verb && covers?(endpoint.pattern, place.pattern) }
    return unless found

    earlier_route, earlier = found
    problem =
      if covers?(place.pattern, earlier.pattern)
        "#{earlier.label} is tried first and matches exactly the same paths, so this route is never reached. " \
          'Remove one of them, or change a path.'
      else
        "#{earlier.label} is tried first and matches every path this route does, so this route is never reached. " \
          'Declare the static route first.'
      end
    Refusals.refused(problem, spots: [earlier_route, route].map { |declared| Refusals.in_path(declared) })
  end

  # @rbs pattern: Array[String | Symbol]
  # @rbs other: Array[String | Symbol]
  # @rbs return: bool
  def covers?(pattern, other)
    pattern.length == other.length &&
      pattern.zip(other).all? { |part, other_part| part == other_part || (part.is_a?(Symbol) && other_part != '') }
  end
end
