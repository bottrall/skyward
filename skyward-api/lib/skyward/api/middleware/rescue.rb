# frozen_string_literal: true

require 'json'

class Skyward::API::Middleware::Rescue
  # @rbs @app: Skyward::API::_RackApp
  # @rbs @report: Skyward::API::Middleware::ErrorReporter
  # @rbs @development: bool

  # @rbs app: Skyward::API::_RackApp
  # @rbs report: Skyward::API::Middleware::ErrorReporter
  # @rbs development: bool
  # @rbs return: void
  def initialize(
    app,
    report:,
    development: ENV.fetch('RACK_ENV') { ENV.fetch('APP_ENV', nil) } == 'development'
  )
    @app = app
    @report = report
    @development = development
    freeze
  end

  # @rbs env: Hash[String, untyped]
  # @rbs return: Skyward::API::rack_response
  def call(env)
    verb = env['REQUEST_METHOD']
    @app.call(env)
  rescue StandardError => e
    @report.call(e, env)
    body = verb == 'HEAD' ? [] : [JSON.generate(problem(e, env['skyward.request_id']))] #: Array[String]
    [500, { 'content-type' => 'application/problem+json' }, body]
  end

  private

  # @rbs exception: StandardError
  # @rbs request_id: String?
  # @rbs return: Hash[Symbol, untyped]
  def problem(exception, request_id)
    problem = { type: 'about:blank', title: 'Internal Server Error', status: 500, request_id: }
    return problem unless @development

    message = Skyward::API::Middleware::Utf8.scrub(exception.message)
    { **problem, detail: "#{exception.class}: #{message}", backtrace: exception.backtrace }
  end
end
