# frozen_string_literal: true

require 'time'
require 'uri'

module Skyward::API::Functions
  # @rbs signatures: String
  # @rbs strict: bool
  # @rbs docs: bool
  # @rbs title: String
  # @rbs version: String
  # @rbs description: String?
  # @rbs schema_names: Hash[Class, String]
  # @rbs scalar_url: String
  # @rbs logger: Skyward::API::_Logger?
  # @rbs on_error: Skyward::API::_OnError?
  # @rbs max_body_size: Integer
  # @rbs &: (Skyward::API::Assembly::Builder) -> void
  # @rbs return: Skyward::API::Assembly::Application
  def app(
    signatures: 'sig',
    strict: false,
    docs: false,
    title: 'API',
    version: '0.1.0',
    description: nil,
    schema_names: {},
    scalar_url: Skyward::API::OpenAPI::Docs::SCALAR_URL,
    logger: Skyward::API::Middleware::LineLogger.new($stdout),
    on_error: nil,
    max_body_size: 1_048_576,
    &
  )
    raise ArgumentError, "Skyward.app needs a block that mounts the app's APIs" unless block_given?

    builder = Skyward::API::Assembly::Builder.new
    yield builder
    builder.freeze
    endpoints = Skyward::API::Assembly::Boot.endpoints(
      builder.mounts,
      providers: builder.providers,
      reader: Skyward::Core::Types::Reader.new(Skyward::Core::Signatures.load(signatures)),
      max_body_size:,
      strict:
    )
    static = Skyward::API::Assembly::Static.new(builder.statics)
    openapi = -> { Skyward::API::OpenAPI.document(endpoints, title:, version:, description:, schema_names:) }
    documents =
      if docs
        json = Skyward::API::OpenAPI.json(endpoints, static:, document: openapi)
        page = Skyward::API::OpenAPI::Docs.page(title:, scalar_url:)
        document = Skyward::API::Assembly::Dispatcher::Document
        {
          Skyward::API::OpenAPI::PATH => document.new(type: Skyward::API::OpenAPI::JSON_TYPE, body: json),
          Skyward::API::OpenAPI::Docs::PATH => document.new(type: Skyward::API::OpenAPI::Docs::HTML_TYPE, body: page)
        }
      else
        {} #: Hash[String, Skyward::API::Assembly::Dispatcher::Document]
      end
    app = Skyward::API::Middleware::Rescue.new(
      Skyward::API::Assembly::Dispatcher.new(
        Skyward::API::Routing::Router.new(endpoints),
        static,
        builder.middleware,
        documents
      ),
      logger:,
      on_error:
    )
    logged = logger ? Skyward::API::Middleware::RequestLog.new(app, logger:) : app
    Skyward::API::Assembly::Application.new(
      Skyward::API::Middleware::RequestId.new(logged, generate: -> { SecureRandom.uuid }),
      endpoints:,
      openapi:
    )
  end

  # @rbs [T] (T value, ?headers: Skyward::API::headers) -> Skyward::API::Responses::Created[T]
  def created(value, headers: {}) = Skyward::API::Responses::Created.new(value:, headers:)

  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::NoContent
  def no_content(headers: {}) = Skyward::API::Responses::NoContent.new(headers:)

  # @rbs detail: String
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::BadRequest
  def bad_request(detail, headers: {}) = Skyward::API::Responses::BadRequest.new(detail:, headers:)

  # @rbs detail: String
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::Unauthorized
  def unauthorized(detail, headers: {}) = Skyward::API::Responses::Unauthorized.new(detail:, headers:)

  # @rbs detail: String
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::Forbidden
  def forbidden(detail, headers: {}) = Skyward::API::Responses::Forbidden.new(detail:, headers:)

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
  def redirect(to, status: 303, headers: {})
    statuses = [301, 302, 303, 307, 308]
    unless statuses.include?(status)
      raise ArgumentError, "A redirect's status must be one of #{statuses.join(', ')}, not #{status}"
    end

    raise ArgumentError, "A redirect's location can't contain a line break: #{to.inspect}" if to.match?(/[\r\n]/)

    Skyward::API::Responses::Redirect.new(to:, status:, headers:)
  end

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
