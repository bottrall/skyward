# frozen_string_literal: true

require 'json'

class Skyward::API::CLI::Serve::Reloader
  INTERVAL = 0.5 #: Float

  # @rbs @watch: ^() -> Hash[String, Time]
  # @rbs @load: ^() -> Skyward::API::_RackApp
  # @rbs @generate: ^() -> String?
  # @rbs @clock: ^() -> Float
  # @rbs @mutex: Thread::Mutex
  # @rbs @checked_at: Float
  # @rbs @files: Hash[String, Time]
  # @rbs @sources: Hash[String, Time]
  # @rbs @failure: String?
  # @rbs @app: Skyward::API::_RackApp

  # @rbs watch: ^() -> Hash[String, Time]
  # @rbs load: ^() -> Skyward::API::_RackApp
  # @rbs generate: ^() -> String?
  # @rbs clock: ^() -> Float
  # @rbs return: void
  def initialize(watch:, load:, generate:, clock:)
    @watch = watch
    @load = load
    @generate = generate
    @clock = clock
    @mutex = Thread::Mutex.new
    @checked_at = clock.call
    @sources = {}
    @failure = nil
    @files = watch.call
    @app = attempt
  end

  # @rbs env: Hash[String, untyped]
  # @rbs return: Skyward::API::rack_response
  def call(env) = @mutex.synchronize { current }.call(env)

  # @rbs return: void
  def regenerate
    @mutex.synchronize { generate(@watch.call) }
  rescue StandardError
    nil
  end

  private

  # @rbs return: Skyward::API::_RackApp
  def current
    now = @clock.call
    return @app if now - @checked_at < INTERVAL

    @checked_at = now
    files = @watch.call
    return @app if files == @files

    @files = files
    @app = attempt
  end

  # @rbs return: Skyward::API::_RackApp
  def attempt
    failure = generate(@files)
    return failed(Skyward::Core::BootError.new(failure)) if failure

    @load.call
  rescue StandardError, ScriptError => e
    failed(e)
  end

  # @rbs files: Hash[String, Time]
  # @rbs return: String?
  def generate(files)
    sources = files.select { |file, _time| file.end_with?('.rb') }
    return @failure if sources == @sources

    @failure = @generate.call
    @sources = sources
    @failure
  end

  # @rbs error: Exception
  # @rbs return: Skyward::API::_RackApp
  def failed(error)
    ->(env) { failure(error, env) } #: ^(Hash[String, untyped]) -> Skyward::API::rack_response
  end

  # @rbs error: Exception
  # @rbs env: Hash[String, untyped]
  # @rbs return: Skyward::API::rack_response
  def failure(error, env)
    message = String.new(error.message, encoding: Encoding::UTF_8).scrub
    problem = {
      type: 'about:blank',
      title: 'Internal Server Error',
      status: 500,
      detail: "#{error.class}: #{message}",
      backtrace: error.backtrace || []
    }
    body = env['REQUEST_METHOD'] == 'HEAD' ? [] : [JSON.generate(problem)] #: Array[String]
    [500, { 'content-type' => 'application/problem+json' }, body]
  end
end
