# frozen_string_literal: true

require 'json'

class Skyward::API::Serializer
  JSON_TYPE = { 'content-type' => 'application/json' }.freeze #: Hash[String, String]

  EVENT_STREAM = {
    'content-type' => 'text/event-stream',
    'cache-control' => 'no-store, no-transform',
    'x-accel-buffering' => 'no'
  }.freeze #: Hash[String, String]

  Problem = Data.define(
    :status, #: Integer
    :title #: String
  )

  Producer = Data.define(
    :block #: ^(Skyward::API::ByteStream) -> void
  )

  PROBLEMS = {
    Skyward::API::Responses::BadRequest => Problem.new(status: 400, title: 'Bad Request'),
    Skyward::API::Responses::Unauthorized => Problem.new(status: 401, title: 'Unauthorized'),
    Skyward::API::Responses::Forbidden => Problem.new(status: 403, title: 'Forbidden'),
    Skyward::API::Responses::NotFound => Problem.new(status: 404, title: 'Not Found'),
    Skyward::API::Responses::Conflict => Problem.new(status: 409, title: 'Conflict'),
    Skyward::API::Responses::Unprocessable => Problem.new(status: 422, title: 'Unprocessable Content')
  }.freeze #: Hash[Class, Problem]

  # @rbs @label: String
  # @rbs @writer: Writers::Writer

  # @rbs returns: Array[Skyward::API::Routing::Router::returned | Skyward::API::Routing::Router::Nothing]
  # @rbs label: String
  # @rbs return: void
  def initialize(returns, label:)
    @label = label
    @writer = Writers.union(returns.map { |member| compile(member) })
    freeze
  end

  # @rbs value: untyped
  # @rbs return: Skyward::API::rack
  def call(value) = fitted(@writer.write.call(value))

  private

  # @rbs written: untyped
  # @rbs return: untyped
  def fitted(written)
    raise Skyward::API::ReturnTypeError, message(written) if written.is_a?(Writers::Misfit)

    written
  end

  # @rbs member: Skyward::API::Routing::Router::returned | Skyward::API::Routing::Router::Nothing
  # @rbs return: Writers::Writer
  def compile(member)
    case member
    when Skyward::API::Routing::Router::Created then created(Writers.writer(member.type))
    when Skyward::API::Routing::Router::Events then events(Writers.writer(member.type))
    when Skyward::API::Routing::Router::Bytes then bytes
    when Skyward::API::Routing::Router::Response then response(member.klass)
    when Skyward::API::Routing::Router::Rack then rack
    when Skyward::API::Routing::Router::Nothing
      none = :nil?.to_proc #: untyped
      Writers.unchanged('nil', none)
    else ok(Writers.writer(member))
    end
  end

  # @rbs writer: Writers::Writer
  # @rbs return: Writers::Writer
  def ok(writer)
    writer.with(write: ->(value) { json(writer.write.call(value), 200, JSON_TYPE.dup) })
  end

  # @rbs writer: Writers::Writer
  # @rbs return: Writers::Writer
  def created(writer)
    Writers.checked(
      "Skyward::API::Responses::Created[#{writer.name}]",
      ->(given) { given.is_a?(Skyward::API::Responses::Created) },
      lambda do |given|
        json(Writers.within('.value', writer.write.call(given.value)), 201, { **JSON_TYPE, **given.headers })
      end
    )
  end

  # @rbs writer: Writers::Writer
  # @rbs return: Writers::Writer
  def events(writer)
    encode = ->(data) { JSON.generate(fitted(Writers.within('.event', writer.write.call(data)))) }
    Writers.checked(
      "Skyward::API::Responses::Events[#{writer.name}]",
      ->(given) { given.is_a?(Skyward::API::Responses::Events) },
      lambda do |given|
        block = ->(stream) { given.block.call(Skyward::API::EventStream.new(stream, encode:)) }
        [200, { **EVENT_STREAM, **given.headers }, Producer.new(block:)]
      end
    )
  end

  # @rbs return: Writers::Writer
  def bytes
    Writers.checked(
      'Skyward::API::Responses::Bytes',
      ->(given) { given.is_a?(Skyward::API::Responses::Bytes) },
      lambda do |given|
        headers = { 'content-type' => given.content_type, 'cache-control' => 'no-transform', **given.headers }
        [200, headers, Producer.new(block: given.block)]
      end
    )
  end

  # @rbs klass: Class
  # @rbs return: Writers::Writer
  def response(klass)
    problem = PROBLEMS.fetch(klass, nil)
    answer =
      if problem then ->(given) { problem_response(problem, given) }
      elsif klass == Skyward::API::Responses::Redirect then ->(given) { [given.status, { 'location' => given.to, **given.headers }, []] }
      else ->(given) { [204, given.headers.dup, []] }
      end #: ^(untyped) -> Skyward::API::Assembly::Dispatcher::response
    Writers.checked(klass.name.to_s, ->(given) { given.is_a?(klass) }, answer)
  end

  # @rbs return: Writers::Writer
  def rack
    Writers.unchanged(
      'Skyward::API::rack',
      ->(given) { given.is_a?(Array) && given.size == 3 && given[0].is_a?(Integer) && given[1].is_a?(Hash) }
    )
  end

  # @rbs problem: Problem
  # @rbs given: untyped
  # @rbs return: Skyward::API::Assembly::Dispatcher::response
  def problem_response(problem, given)
    body = { type: 'about:blank', title: problem.title, status: problem.status, detail: given.detail }.compact
    [problem.status, { 'content-type' => 'application/problem+json', **given.headers }, [JSON.generate(body)]]
  end

  # @rbs written: untyped
  # @rbs status: Integer
  # @rbs headers: Skyward::API::headers
  # @rbs return: untyped
  def json(written, status, headers)
    written.is_a?(Writers::Misfit) ? written : [status, headers, [JSON.generate(written)]]
  end

  # @rbs misfit: Writers::Misfit
  # @rbs return: String
  def message(misfit)
    return "#{@label} returned #{misfit.got}, which isn't #{misfit.expected}" if misfit.at.empty?

    "#{@label} returned #{misfit.got} at #{misfit.at.delete_prefix('.')}, which isn't #{misfit.expected}, " \
      "in its return type #{@writer.name}"
  end
end
