# frozen_string_literal: true

module Skyward::API::Endpoints::Declared
  extend self

  # @rbs endpoints: Array[Skyward::API::Routing::Router::Endpoint]
  # @rbs return: Array[Skyward::Core::Signatures::Declaration]
  def declarations(endpoints)
    owned = endpoints.group_by { |endpoint| endpoint.api.method(endpoint.to).owner }
    classes = endpoints.map { |endpoint| endpoint.api.class }.uniq
    (classes.flat_map { |klass| parents(klass) } | classes).map do |klass|
      Skyward::Core::Signatures::Declaration.new(klass:, body: body(owned.fetch(klass, [])))
    end
  end

  # @rbs endpoint: Skyward::API::Routing::Router::Endpoint
  # @rbs root: String
  # @rbs return: String
  def signature(endpoint, root: '')
    filled = {
      **endpoint.keywords.to_h { |keyword| [keyword.name, Skyward::Core::Types.written(keyword.type, root:)] },
      **endpoint.providers.to_h { |provider| [provider.name, provided(provider, root)] },
      request: "#{root}Skyward::API::Request"
    }
    keywords = Skyward::API::Endpoints::Keywords.of(endpoint.api.method(endpoint.to))
    taken = keywords.map { |name| "#{name}: #{filled.fetch(name)}" }
    "(#{taken.join(', ')}) -> #{answers(endpoint.returns, root)}"
  end

  # @rbs types: Array[RBS::Types::t?]
  # @rbs root: String
  # @rbs return: String
  def rooted(types, root) = types.join(' | ').gsub(/(?<!\w)::/, root)

  private

  # @rbs klass: Class
  # @rbs return: Array[Class]
  def parents(klass)
    parent = klass.superclass
    parent.nil? || parent == Skyward::API ? [] : [parent, *parents(parent)]
  end

  # @rbs endpoints: Array[Skyward::API::Routing::Router::Endpoint]
  # @rbs return: Array[String]
  def body(endpoints)
    endpoints.group_by(&:to).map do |to, routed|
      "def #{to}: #{routed.map { |endpoint| signature(endpoint, root: '::') }.uniq.join(' | ')}"
    end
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
