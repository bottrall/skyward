# frozen_string_literal: true

module Skyward::API::Endpoints::Answers
  extend self

  RESPONSES = {
    no_content: Skyward::API::Responses::NoContent,
    bad_request: Skyward::API::Responses::BadRequest,
    unauthorized: Skyward::API::Responses::Unauthorized,
    forbidden: Skyward::API::Responses::Forbidden,
    not_found: Skyward::API::Responses::NotFound,
    conflict: Skyward::API::Responses::Conflict,
    unprocessable: Skyward::API::Responses::Unprocessable,
    redirect: Skyward::API::Responses::Redirect
  }.transform_values { |klass| Skyward::API::Routing::Router::Response.new(klass:) }.freeze #: Hash[Symbol, Skyward::API::Routing::Router::Response]

  NAMED = {
    **RESPONSES,
    stream_bytes: Skyward::API::Routing::Router::Bytes.new,
    rack: Skyward::API::Routing::Router::Rack.new
  }.freeze #: Hash[Symbol, Skyward::API::Routing::Router::answer]

  # @rbs value: untyped
  # @rbs return: bool
  def response?(value) = RESPONSES.each_value.any? { |response| value.is_a?(response.klass) }

  # @rbs returns: untyped
  # @rbs others: untyped
  # @rbs return: Array[Skyward::API::Routing::Router::returned]
  def read(returns, others)
    [answer(returns) || Skyward::Core::Types.read(returns), *Array(others).map { |other| other(other) }].uniq.freeze
  end

  private

  # @rbs spec: untyped
  # @rbs return: Skyward::API::Routing::Router::answer?
  def answer(spec)
    case spec
    when Skyward::API::Routing::Router::Created, Skyward::API::Routing::Router::Events then spec
    when Symbol then NAMED[spec]
    end
  end

  # @rbs spec: untyped
  # @rbs return: Skyward::API::Routing::Router::answer
  def other(spec)
    found = answer(spec)
    return found if found

    closest = Skyward::Core::Diagnostics::Suggestion.closest(spec.name, NAMED.keys.map(&:name)) if spec.is_a?(Symbol)
    raise Skyward::Core::Types::Invalid,
          "or: takes responses, such as :not_found or created(Todo), not #{spec.inspect}." \
          "#{" Did you mean :#{closest}?" if closest}"
  end
end
