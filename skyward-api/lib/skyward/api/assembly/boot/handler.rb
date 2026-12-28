# frozen_string_literal: true

module Skyward::API::Assembly::Boot::Handler
  extend self

  # @rbs!
  #   type refused = Skyward::API::Assembly::Boot::Refusals::Refusal?

  RESERVED = %i[body request].freeze #: Array[Symbol]

  UNNAMED = %i[req opt rest keyrest].freeze #: Array[Symbol]

  # @rbs klass: Class
  # @rbs route: Skyward::API::Endpoints::Route
  # @rbs inputs: Array[Skyward::API::Routing::Router::Keyword]
  # @rbs provided: Array[Symbol]
  # @rbs return: refused
  def problem(klass, route, inputs, provided)
    to = route.to #: Symbol
    return hidden(klass, to) unless klass.public_method_defined?(to)

    method = klass.instance_method(to)
    positional(method) || reserved(route, inputs) || repeated(route, inputs) || taken_twice(route, inputs, provided) ||
      misnamed(method, inputs, provided) || untaken(method, inputs) || defaulted(method, inputs)
  end

  # @rbs method: UnboundMethod
  # @rbs return: refused
  def positional(method)
    return unless method.parameters.any? { |kind, _| UNNAMED.include?(kind) }

    Skyward::API::Assembly::Boot::Refusals.refused(
      'The method takes positional arguments or **rest, but Skyward API passes only named keywords. ' \
      'Take each input as a keyword, such as `id:`.',
      spots: [Skyward::Core::Diagnostics::Spots.parameters(method)]
    )
  end

  private

  # @rbs klass: Class
  # @rbs name: Symbol
  # @rbs return: refused
  def hidden(klass, name)
    visibility = klass.private_method_defined?(name) ? 'private' : 'protected'
    Skyward::API::Assembly::Boot::Refusals.refused(
      "`#{name}`, the method under it, is #{visibility}. Move both above `#{visibility}`.",
      spots: [Skyward::Core::Diagnostics::Spots.method_name(klass.instance_method(name))]
    )
  end

  # @rbs route: Skyward::API::Endpoints::Route
  # @rbs inputs: Array[Skyward::API::Routing::Router::Keyword]
  # @rbs return: refused
  def reserved(route, inputs)
    keyword = inputs.find { |input| input.source != :body && RESERVED.include?(input.name) }
    return unless keyword

    Skyward::API::Assembly::Boot::Refusals.refused(
      "#{described(keyword)}, but `#{keyword.name}:` is Skyward API's own keyword. Rename it.",
      spots: [in_path(route, keyword)]
    )
  end

  # @rbs route: Skyward::API::Endpoints::Route
  # @rbs inputs: Array[Skyward::API::Routing::Router::Keyword]
  # @rbs return: refused
  def repeated(route, inputs)
    first, again = inputs.group_by(&:name).each_value.find { |named| named.size > 1 }
    return unless first && again

    name = first.name
    Skyward::API::Assembly::Boot::Refusals.refused(
      "#{described(first)}, and #{again.source == :path ? 'another' : 'its query: has a field'} with that name, " \
      "so `#{name}:` can't be both. Rename one of them.",
      spots: [in_path(route, first)]
    )
  end

  # @rbs route: Skyward::API::Endpoints::Route
  # @rbs keyword: Skyward::API::Routing::Router::Keyword
  # @rbs return: Skyward::Core::Diagnostics::Spot?
  def in_path(route, keyword)
    Skyward::API::Assembly::Boot::Refusals.in_path(route, ":#{keyword.name}") if keyword.source == :path
  end

  # @rbs route: Skyward::API::Endpoints::Route
  # @rbs inputs: Array[Skyward::API::Routing::Router::Keyword]
  # @rbs provided: Array[Symbol]
  # @rbs return: refused
  def taken_twice(route, inputs, provided)
    both = inputs.find { |keyword| provided.include?(keyword.name) }
    return unless both

    name = both.name
    Skyward::API::Assembly::Boot::Refusals.refused(
      "#{described(both)}, but :#{name} is provided too, so `#{name}:` can't be both. Rename one of them.",
      spots: [in_path(route, both)]
    )
  end

  # @rbs method: UnboundMethod
  # @rbs inputs: Array[Skyward::API::Routing::Router::Keyword]
  # @rbs provided: Array[Symbol]
  # @rbs return: refused
  def misnamed(method, inputs, provided)
    taken = Skyward::API::Endpoints::Keywords.of(method)
    filled = [*inputs.map(&:name), *provided, :request]
    unknown = taken.find { |name| !filled.include?(name) }
    return unless unknown

    closest = Skyward::Core::Diagnostics::Suggestion.closest(unknown.to_s, (filled - taken).map(&:to_s))
    Skyward::API::Assembly::Boot::Refusals.refused(
      "The method takes `#{unknown}:`, but nothing fills it: it isn't in the path or query:, and isn't provided. " \
      'Declare it, or remove it.',
      spots: [Skyward::Core::Diagnostics::Spots.keyword_parameter(method, unknown)],
      hint: ("Did you mean `#{closest}:`?" if closest)
    )
  end

  # @rbs method: UnboundMethod
  # @rbs inputs: Array[Skyward::API::Routing::Router::Keyword]
  # @rbs return: refused
  def untaken(method, inputs)
    taken = Skyward::API::Endpoints::Keywords.of(method)
    missing = inputs.find { |keyword| !taken.include?(keyword.name) }
    return unless missing

    name = missing.name
    Skyward::API::Assembly::Boot::Refusals.refused(
      "#{described(missing)}, but the method has no `#{name}:` keyword. Add `#{name}:` to the method.",
      spots: [Skyward::Core::Diagnostics::Spots.method_name(method)]
    )
  end

  # @rbs method: UnboundMethod
  # @rbs inputs: Array[Skyward::API::Routing::Router::Keyword]
  # @rbs return: refused
  def defaulted(method, inputs)
    optional = method.parameters.filter_map { |kind, name| name if kind == :key }
    keyword = inputs.find { |filled| optional.include?(filled.name) }
    return unless keyword

    name = keyword.name
    Skyward::API::Assembly::Boot::Refusals.refused(
      "`#{name}:` has a default in the method, which never applies, since every request fills it. " \
      "#{keyword.source == :query ? "Move it to the field's default:." : 'Remove it.'}",
      spots: [Skyward::Core::Diagnostics::Spots.keyword_parameter(method, name)]
    )
  end

  # @rbs keyword: Skyward::API::Routing::Router::Keyword
  # @rbs return: String
  def described(keyword)
    case keyword.source
    when :path then "The route has a path parameter :#{keyword.name}"
    when :query then "The route's query: has a field #{keyword.name}"
    else 'The route takes a body:'
    end
  end
end
