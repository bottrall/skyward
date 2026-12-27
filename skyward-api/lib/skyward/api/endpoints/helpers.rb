# frozen_string_literal: true

require 'time'
require 'uri'

module Skyward::API::Endpoints::Helpers
  private

  # @rbs [T] (T value, ?headers: Skyward::API::headers) -> Skyward::API::Responses::Created[T]
  def created(value, headers: {}) = Skyward::API::Responses::Created.new(value:, headers:)

  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::NoContent
  def no_content(headers: {}) = Skyward::API::Responses::NoContent.new(headers:)

  # @rbs [T] (?headers: Skyward::API::headers) { (Skyward::API::EventStream[T]) -> void } -> Skyward::API::Responses::Events[T]
  def stream_events(headers: {}, &block) = Skyward::API::Responses::Events.new(headers:, block:)

  # @rbs content_type: String
  # @rbs headers: Skyward::API::headers
  # @rbs &block: (Skyward::API::ByteStream) -> void
  # @rbs return: Skyward::API::Responses::Bytes
  def stream_bytes(content_type, headers: {}, &block)
    Skyward::API::Responses::Bytes.new(content_type:, headers:, block:)
  end

  # @rbs detail: String
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::BadRequest
  def bad_request(detail, headers: {}) = Skyward.bad_request(detail, headers:)

  # @rbs detail: String
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::Unauthorized
  def unauthorized(detail, headers: {}) = Skyward.unauthorized(detail, headers:)

  # @rbs detail: String
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::Forbidden
  def forbidden(detail, headers: {}) = Skyward.forbidden(detail, headers:)

  # @rbs detail: String?
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::NotFound
  def not_found(detail = nil, headers: {}) = Skyward::API::Responses::NotFound.new(detail:, headers:)

  # @rbs detail: String
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::Conflict
  def conflict(detail, headers: {}) = Skyward::API::Responses::Conflict.new(detail:, headers:)

  # @rbs detail: String
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::Unprocessable
  def unprocessable(detail, headers: {}) = Skyward::API::Responses::Unprocessable.new(detail:, headers:)

  # @rbs to: String
  # @rbs status: Integer
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::Redirect
  def redirect(to, status: 303, headers: {}) = Skyward.redirect(to, status:, headers:)

  # @rbs name: String
  # @rbs value: String
  # @rbs max_age: Integer?
  # @rbs expires: Time?
  # @rbs domain: String?
  # @rbs path: String
  # @rbs secure: bool
  # @rbs http_only: bool
  # @rbs same_site: :strict | :lax | :none
  # @rbs partitioned: bool
  # @rbs return: String
  def cookie(
    name,
    value,
    max_age: nil,
    expires: nil,
    domain: nil,
    path: '/',
    secure: true,
    http_only: true,
    same_site: :strict,
    partitioned: false
  )
    unless name.match?(/\A[\w!#$%&'*+.^`|~-]+\z/)
      raise ArgumentError, "A cookie's name can only have letters, digits and !#$%&'*+-.^_`|~, not #{name.inspect}"
    end

    unless domain.nil? || domain.match?(/\A[a-zA-Z\d.-]+\z/)
      raise ArgumentError, "A cookie's domain can only have letters, digits, dots and hyphens, not #{domain.inspect}"
    end

    unless path.match?(%r{\A/[ -:<-~]*\z})
      raise ArgumentError, "A cookie's path must start with / and be printable ASCII without a ;, not #{path.inspect}"
    end

    site = { strict: 'Strict', lax: 'Lax', none: 'None' }.fetch(same_site) do
      raise ArgumentError, "A cookie's same_site must be :strict, :lax or :none, not #{same_site.inspect}"
    end

    [
      "#{name}=#{URI.encode_uri_component(value)}",
      ("Domain=#{domain}" if domain),
      "Path=#{path}",
      ("Max-Age=#{max_age}" if max_age),
      ("Expires=#{expires.httpdate}" if expires),
      ('Secure' if secure),
      ('HttpOnly' if http_only),
      "SameSite=#{site}",
      ('Partitioned' if partitioned)
    ].compact.join('; ')
  end
end
