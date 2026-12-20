# frozen_string_literal: true

require 'json'
require 'time'

class Skyward::API::Middleware::RequestLog
  # @rbs @app: Skyward::API::_RackApp
  # @rbs @logger: Skyward::API::_Logger
  # @rbs @now: ^() -> Time
  # @rbs @clock_ms: ^() -> Float

  # @rbs app: Skyward::API::_RackApp
  # @rbs logger: Skyward::API::_Logger
  # @rbs now: ^() -> Time
  # @rbs clock_ms: ^() -> Float
  # @rbs return: void
  def initialize(
    app,
    logger:,
    now: -> { Time.now },
    clock_ms: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond) }
  )
    @app = app
    @logger = logger
    @now = now
    @clock_ms = clock_ms
    freeze
  end

  # @rbs env: Hash[String, untyped]
  # @rbs return: Skyward::API::rack_response
  def call(env)
    time = @now.call.getutc.iso8601(3)
    method = env['REQUEST_METHOD']
    path = String.new("#{env['SCRIPT_NAME']}#{env['PATH_INFO']}", encoding: Encoding::UTF_8).scrub
    started = @clock_ms.call
    response = @app.call(env)
    @logger.info(
      JSON.generate(
        {
          time:,
          method:,
          path:,
          status: response.first,
          duration_ms: (@clock_ms.call - started).round(2),
          request_id: env['skyward.request_id']
        }
      )
    )
    response
  end
end
