# frozen_string_literal: true

require 'rbs'

module Skyward::API::Assembly::Boot::Steps
  extend self

  REQUEST = RBS::Parser.parse_type('::Skyward::API::Request') #: RBS::Types::t?

  ANY = RBS::Types::Bases::Any.new(location: nil) #: RBS::Types::Bases::Any

  # @rbs providers: Hash[Symbol, Skyward::API::_Provider & Object]
  # @rbs lookup: Skyward::Core::Signatures::Lookup
  # @rbs return: Hash[Symbol, Skyward::API::Routing::Router::Provider]
  def providers(providers, lookup)
    single = providers.filter_map { |name, callable| single_object(name, callable) }.first
    raise Skyward::Core::BootError, single if single

    providers.to_h { |name, callable| [name, provider(name, callable, lookup)] }
  end

  # @rbs api: Skyward::API
  # @rbs declared: Skyward::API::Endpoints::Hook
  # @rbs providers: Hash[Symbol, Skyward::API::Routing::Router::Provider]
  # @rbs lookup: Skyward::Core::Signatures::Lookup
  # @rbs return: Skyward::API::Routing::Router::Hook
  def hook(api, declared, providers, lookup)
    result = misdeclared(api.class, declared) || compiled(api, declared.name, providers, lookup)
    case result
    when Skyward::API::Assembly::Boot::Refusals::Refusal
      label = "#{api.class} before :#{declared.name}"
      raise Skyward::Core::BootError, Skyward::API::Assembly::Boot::Refusals.explained(label, result)
    else result
    end
  end

  private

  # @rbs callable: Skyward::API::_Provider & Object
  # @rbs return: Method
  def call_method(callable) = callable.is_a?(Method) ? callable : callable.method(:call)

  # @rbs name: Symbol
  # @rbs callable: Skyward::API::_Provider & Object
  # @rbs return: String?
  def single_object(name, callable)
    method = call_method(callable)
    return unless method.receiver.is_a?(Module) || method.owner.singleton_class?

    "The :#{name} provider's `#{method.name}` is defined on a single object, such as a module or a class, " \
      "and Skyward API can't read the signature of those. Provide an instance of a class."
  end

  # @rbs name: Symbol
  # @rbs callable: Skyward::API::_Provider & Object
  # @rbs lookup: Skyward::Core::Signatures::Lookup
  # @rbs return: Skyward::API::Routing::Router::Provider
  def provider(name, callable, lookup)
    method = call_method(callable)
    responses, value = returned(lookup.function(method.owner, method.name))
    Skyward::API::Routing::Router::Provider.new(
      name:,
      callable:,
      value: (value unless value == [ANY]),
      responses:,
      serializer: Skyward::API::Serializer.new(any_response(responses, value), label: "The :#{name} provider")
    )
  end

  # @rbs klass: Class & Skyward::API::Endpoints::Declarations
  # @rbs declared: Skyward::API::Endpoints::Hook
  # @rbs return: Skyward::API::Assembly::Boot::Refusals::Refusal?
  def misdeclared(klass, declared)
    name = declared.name
    unless klass.method_defined?(name) || klass.private_method_defined?(name)
      spot = Skyward::Core::Diagnostics::Spots.symbol(declared.file, declared.line, call: :before, value: name)
      closest = Skyward::Core::Diagnostics::Suggestion.closest(name.to_s, own_methods(klass))
      return Skyward::API::Assembly::Boot::Refusals.refused(
        "#{klass} has no method `#{name}`. Define it, or change the name.",
        spots: [spot],
        hint: ("Did you mean before :#{closest}?" if closest)
      )
    end

    only = declared.only
    endpoints = klass.routes.map(&:to)
    return if only.nil? || endpoints.include?(only)

    closest = Skyward::Core::Diagnostics::Suggestion.closest(only.to_s, endpoints.map(&:to_s))
    Skyward::API::Assembly::Boot::Refusals.refused(
      "Its only: names `#{only}`, but no route of #{klass} is above that method, so the hook would never run. " \
      'Name a method with a route, or leave out only:.',
      spots: [Skyward::Core::Diagnostics::Spots.keyword_value(declared.file, declared.line, call: :before, key: :only)],
      hint: ("Did you mean only: :#{closest}?" if closest)
    )
  end

  # @rbs klass: Class
  # @rbs return: Array[String]
  def own_methods(klass)
    methods = klass.instance_methods + klass.private_instance_methods
    (methods - Skyward::API.instance_methods - Skyward::API.private_instance_methods).map(&:to_s)
  end

  # @rbs api: Skyward::API
  # @rbs name: Symbol
  # @rbs providers: Hash[Symbol, Skyward::API::Routing::Router::Provider]
  # @rbs lookup: Skyward::Core::Signatures::Lookup
  # @rbs return: Skyward::API::Routing::Router::Hook | Skyward::API::Assembly::Boot::Refusals::Refusal
  def compiled(api, name, providers, lookup)
    klass = api.class
    method = klass.instance_method(name)
    misfit = Skyward::API::Assembly::Boot::Handler.positional(method) || unprovided(method, providers)
    return misfit if misfit

    function = lookup.function(method.owner, name)
    keywords = Skyward::API::Endpoints::Keywords.of(method)
    responses, others = returned(function)
    others = others.grep_v(RBS::Types::Bases::Nil)
    mistyped = mistyped(method, function, providers) || unanswered(method, others)
    return mistyped if mistyped

    Skyward::API::Routing::Router::Hook.new(
      callable: api.method(name),
      keywords:,
      providers: (keywords - [:request]).map { |keyword| providers.fetch(keyword) },
      responses:,
      serializer: Skyward::API::Serializer.new(
        [*any_response(responses, others), Skyward::API::Routing::Router::Nothing.new],
        label: "#{klass}##{name}"
      )
    )
  end

  # @rbs method: UnboundMethod
  # @rbs providers: Hash[Symbol, Skyward::API::Routing::Router::Provider]
  # @rbs return: Skyward::API::Assembly::Boot::Refusals::Refusal?
  def unprovided(method, providers)
    given = [*providers.keys, :request]
    name = Skyward::API::Endpoints::Keywords.of(method).find { |keyword| !given.include?(keyword) }
    return unless name

    closest = Skyward::Core::Diagnostics::Suggestion.closest(name.to_s, given.map(&:to_s))
    Skyward::API::Assembly::Boot::Refusals.refused(
      "A hook runs before the inputs are read, so it takes only provided names and `request:`, but `#{name}:` " \
      'is neither. Provide it, or read it from `request:`.',
      spots: [Skyward::Core::Diagnostics::Spots.keyword_parameter(method, name)],
      hint: ("Did you mean `#{closest}:`?" if closest)
    )
  end

  # @rbs method: UnboundMethod
  # @rbs function: RBS::Types::function?
  # @rbs providers: Hash[Symbol, Skyward::API::Routing::Router::Provider]
  # @rbs return: Skyward::API::Assembly::Boot::Refusals::Refusal?
  def mistyped(method, function, providers)
    return unless function.is_a?(RBS::Types::Function)

    given = { **providers.transform_values(&:value), request: [REQUEST] }.compact #: Hash[Symbol, Array[RBS::Types::t?]]
    typed = function.required_keywords.merge(function.optional_keywords).transform_values(&:type)
    name, type = typed.find do |keyword, declared|
      given.key?(keyword) && parts(declared) != [ANY] && parts(declared).to_set != given.fetch(keyword).to_set
    end
    return unless name && type

    Skyward::API::Assembly::Boot::Refusals.refused(
      "`#{name}:` is typed as #{written([type])}, but it's given #{written(given.fetch(name))}. " \
      'Give them the same type.',
      spots: [Skyward::Core::Diagnostics::Spots.keyword_parameter(method, name)]
    )
  end

  # @rbs method: UnboundMethod
  # @rbs others: Array[RBS::Types::t]
  # @rbs return: Skyward::API::Assembly::Boot::Refusals::Refusal?
  def unanswered(method, others)
    return if (others - [ANY]).empty?

    Skyward::API::Assembly::Boot::Refusals.refused(
      'A hook returns nil to carry on, or a response value, such as Skyward::API::Responses::Forbidden, to stop ' \
      "the request, but its signature returns #{written(others)}.",
      spots: [Skyward::Core::Diagnostics::Spots.method_name(method)]
    )
  end

  # @rbs function: RBS::Types::function?
  # @rbs return: [Array[Skyward::API::Routing::Router::Response], Array[RBS::Types::t]]
  def returned(function)
    responses, others = parts(function&.return_type || ANY).partition { |part| response_value(part) }
    [responses.filter_map { |part| response_value(part) }, others]
  end

  # @rbs responses: Array[Skyward::API::Routing::Router::Response]
  # @rbs others: Array[RBS::Types::t]
  # @rbs return: Array[Skyward::API::Routing::Router::Response]
  def any_response(responses, others)
    others.include?(ANY) ? Skyward::API::Endpoints::Answers::RESPONSES.values : responses
  end

  # @rbs type: RBS::Types::t
  # @rbs return: Array[RBS::Types::t]
  def parts(type)
    case type
    when RBS::Types::Union then type.types.flat_map { |member| parts(member) }
    when RBS::Types::Optional then [*parts(type.type), RBS::Types::Bases::Nil.new(location: nil)]
    else [type]
    end
  end

  # @rbs type: RBS::Types::t
  # @rbs return: Skyward::API::Routing::Router::Response?
  def response_value(type)
    return unless type.is_a?(RBS::Types::ClassInstance)

    Skyward::API::Endpoints::Answers::RESPONSES.each_value.find { |response| type.name.to_s == "::#{response.klass}" }
  end

  # @rbs types: Array[RBS::Types::t?]
  # @rbs return: String
  def written(types)
    types.empty? ? 'only responses' : Skyward::API::Endpoints::Declared.rooted(types, '')
  end
end
