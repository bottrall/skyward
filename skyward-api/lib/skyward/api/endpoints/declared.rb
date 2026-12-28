# frozen_string_literal: true

module Skyward::API::Endpoints::Declared
  extend self

  # @rbs! type signed = [Method | UnboundMethod, String]

  # @rbs classes: Array[singleton(Skyward::API)]
  # @rbs endpoints: Array[Skyward::API::Routing::Router::Endpoint]
  # @rbs providers: Hash[Symbol, Skyward::API::Routing::Router::Provider]
  # @rbs return: Array[Skyward::Core::Signatures::Declaration]
  def declarations(classes, endpoints:, providers:)
    named = classes.sort_by(&:to_s)
    mounted = endpoints.map { |endpoint| [endpoint.api.method(endpoint.to), signature(endpoint, root: '::')] } #: Array[signed]
    routed = named.flat_map { |klass| unmounted(klass, providers) }
    types = { **by_method(routed), **by_method(mounted) }
    named.map do |klass|
      body = types.filter_map { |(owner, name), written| "def #{name}: #{written.join(' | ')}" if owner == klass }
      Skyward::Core::Signatures::Declaration.new(klass:, body:)
    end
  end

  # @rbs endpoint: Skyward::API::Routing::Router::Endpoint
  # @rbs root: String
  # @rbs return: String
  def signature(endpoint, root: '')
    method = endpoint.api.method(endpoint.to)
    typed(method, endpoint.keywords, endpoint.providers, endpoint.returns, root)
  end

  # @rbs types: Array[RBS::Types::t?]
  # @rbs root: String
  # @rbs return: String
  def rooted(types, root) = types.join(' | ').gsub(/(?<!\w)::/, root)

  private

  # @rbs signed: Array[signed]
  # @rbs return: Hash[[Module, Symbol], Array[String]]
  def by_method(signed)
    found = signed.group_by { |method, _| [method.owner, method.name] } #: Hash[[Module, Symbol], Array[signed]]
    found.transform_values { |types| types.map { |_, type| type }.uniq }
  end

  # @rbs klass: singleton(Skyward::API)
  # @rbs providers: Hash[Symbol, Skyward::API::Routing::Router::Provider]
  # @rbs return: Array[signed]
  def unmounted(klass, providers)
    klass.routes.map do |route|
      to = route.to #: Symbol
      method = klass.instance_method(to)
      inputs = Skyward::API::Assembly::Boot.keywords(route)
      [method, typed(method, inputs, providers.values, route.returns, '::')]
    end
  end

  # @rbs method: Method | UnboundMethod
  # @rbs inputs: Array[Skyward::API::Routing::Router::Keyword]
  # @rbs providers: Array[Skyward::API::Routing::Router::Provider]
  # @rbs returns: Array[Skyward::API::Routing::Router::returned]
  # @rbs root: String
  # @rbs return: String
  def typed(method, inputs, providers, returns, root)
    filled = {
      **providers.to_h { |provider| [provider.name, provided(provider, root)] },
      **inputs.to_h { |keyword| [keyword.name, Skyward::Core::Types.written(keyword.type, root:)] },
      request: "#{root}Skyward::API::Request"
    }
    taken = Skyward::API::Endpoints::Keywords.of(method).map { |name| "#{name}: #{filled.fetch(name, 'untyped')}" }
    "(#{taken.join(', ')}) -> #{answers(returns, root)}"
  end

  # @rbs members: Array[Skyward::API::Routing::Router::returned]
  # @rbs root: String
  # @rbs return: String
  def answers(members, root)
    written = members.map { |member| answer(member, root) }.join(' | ')
    members.one? && !plural?(members.fetch(0)) ? written : "(#{written})"
  end

  # @rbs member: Skyward::API::Routing::Router::returned
  # @rbs return: bool
  def plural?(member)
    member.is_a?(Skyward::Core::Types::Union) || (member.is_a?(Skyward::Core::Types::Enum) && !member.values.one?)
  end

  # @rbs provider: Skyward::API::Routing::Router::Provider
  # @rbs root: String
  # @rbs return: String
  def provided(provider, root)
    value = provider.value
    return 'untyped' if value.nil?
    return 'bot' if value.empty?

    rooted(value, root)
  end

  # @rbs member: Skyward::API::Routing::Router::returned
  # @rbs root: String
  # @rbs return: String
  def answer(member, root)
    responses = "#{root}Skyward::API::Responses"
    case member
    when Skyward::API::Routing::Router::Created
      "#{responses}::Created[#{Skyward::Core::Types.written(member.type, root:)}]"
    when Skyward::API::Routing::Router::Events
      "#{responses}::Events[#{Skyward::Core::Types.written(member.type, root:)}]"
    when Skyward::API::Routing::Router::Bytes then "#{responses}::Bytes"
    when Skyward::API::Routing::Router::Response then "#{root}#{member.klass}"
    when Skyward::API::Routing::Router::Rack then "#{root}Skyward::API::rack"
    else Skyward::Core::Types.written(member, root:)
    end
  end
end
