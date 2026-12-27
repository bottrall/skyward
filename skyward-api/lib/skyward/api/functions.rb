# frozen_string_literal: true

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
    report = Skyward::API::Middleware::ErrorReporter.new(logger:, on_error:)
    app = Skyward::API::Middleware::Rescue.new(
      Skyward::API::Assembly::Dispatcher.new(
        Skyward::API::Routing::Router.new(endpoints),
        static,
        builder.middleware,
        documents,
        report:
      ),
      report:
    )
    logged = logger ? Skyward::API::Middleware::RequestLog.new(app, logger:) : app
    Skyward::API::Assembly::Application.new(
      Skyward::API::Middleware::RequestId.new(logged, generate: -> { SecureRandom.uuid }),
      endpoints:,
      openapi:
    )
  end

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
end
