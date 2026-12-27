# frozen_string_literal: true

require 'json'

class Skyward::API::Middleware::ErrorReporter
  # @rbs @logger: Skyward::API::_Logger?
  # @rbs @on_error: Skyward::API::_OnError?

  # @rbs logger: Skyward::API::_Logger?
  # @rbs on_error: Skyward::API::_OnError?
  # @rbs return: void
  def initialize(logger:, on_error:)
    @logger = logger
    @on_error = on_error
    freeze
  end

  # @rbs exception: StandardError
  # @rbs env: Hash[String, untyped]
  # @rbs return: void
  def call(exception, env)
    request_id = env['skyward.request_id']
    log(exception, request_id)
    report(exception, env, request_id)
  end

  private

  # @rbs exception: StandardError
  # @rbs request_id: String?
  # @rbs return: void
  def log(exception, request_id)
    @logger&.info(
      JSON.generate(
        {
          level: 'error',
          request_id:,
          class: exception.class.name,
          message: Skyward::API::Middleware::Utf8.scrub(exception.message),
          backtrace: exception.backtrace
        }
      )
    )
  end

  # @rbs exception: StandardError
  # @rbs env: Hash[String, untyped]
  # @rbs request_id: String?
  # @rbs return: void
  def report(exception, env, request_id)
    @on_error&.call(exception, env)
  rescue StandardError => e
    log(e, request_id)
  end
end
