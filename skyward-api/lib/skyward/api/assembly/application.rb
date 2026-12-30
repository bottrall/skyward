# frozen_string_literal: true

class Skyward::API::Assembly::Application
  # @rbs @app: Skyward::API::_RackApp
  # @rbs @openapi: ^() -> Skyward::API::OpenAPI::schema

  # @dynamic endpoints
  attr_reader :endpoints #: Array[Skyward::API::Routing::Router::Endpoint]

  # @dynamic providers
  attr_reader :providers #: Hash[Symbol, Skyward::API::Routing::Router::Provider]

  # @rbs app: Skyward::API::_RackApp
  # @rbs endpoints: Array[Skyward::API::Routing::Router::Endpoint]
  # @rbs providers: Hash[Symbol, Skyward::API::Routing::Router::Provider]
  # @rbs openapi: ^() -> Skyward::API::OpenAPI::schema
  # @rbs return: void
  def initialize(app, endpoints:, providers:, openapi:)
    @app = app
    @endpoints = endpoints
    @providers = providers
    @openapi = openapi
    freeze
  end

  # @rbs env: Hash[String, untyped]
  # @rbs return: Skyward::API::rack_response
  def call(env) = @app.call(env)

  # @rbs return: Skyward::API::OpenAPI::schema
  def openapi = @openapi.call
end
