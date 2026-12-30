# frozen_string_literal: true

require 'json'

module Skyward::API::OpenAPI
  extend self

  # @rbs!
  #   type schema = Hash[Symbol, untyped]
  #   type form = :request | :partial | :response

  Answer = Data.define(
    :status, #: String
    :media_type, #: String?
    :schema #: schema?
  )

  PATH = '/openapi.json' #: String

  SERVED = {
    PATH => 'the OpenAPI document',
    Docs::PATH => 'the API reference'
  }.freeze #: Hash[String, String]

  COMPONENT_NAME = /\A[A-Za-z0-9._-]+\z/ #: Regexp

  JSON_TYPE = 'application/json' #: String

  PROBLEM_TYPE = 'application/problem+json' #: String

  SCALARS = {
    string: { type: 'string' },
    integer: { type: 'integer' },
    float: { type: 'number' },
    decimal: { type: 'string', format: 'decimal' },
    boolean: { type: 'boolean' },
    date: { type: 'string', format: 'date' },
    time: { type: 'string', format: 'date-time' },
    uuid: { type: 'string', format: 'uuid' },
    bytes: { type: 'string', contentEncoding: 'base64' },
    int32: { type: 'integer', format: 'int32' },
    int16: { type: 'integer', format: 'int16' },
    json: { type: 'object' },
    untyped: {} #: schema
  }.freeze #: Hash[Skyward::Core::Types::scalar, schema]

  BYTES_TYPE = Skyward::Core::Types::Scalar.new(name: :bytes) #: Skyward::Core::Types::Scalar

  DECIMAL_TYPE = Skyward::Core::Types::Scalar.new(name: :decimal) #: Skyward::Core::Types::Scalar

  UNTYPED_TYPE = Skyward::Core::Types::Scalar.new(name: :untyped) #: Skyward::Core::Types::Scalar

  NULL = { type: 'null' }.freeze #: schema

  PROBLEM = { '$ref': '#/components/schemas/Problem' }.freeze #: schema

  PROBLEM_SCHEMA = {
    type: 'object',
    properties: {
      type: { type: 'string' },
      title: { type: 'string' },
      status: { type: 'integer' },
      detail: { type: 'string' },
      errors: {
        type: 'array',
        items: {
          type: 'object',
          properties: { at: { type: 'string' }, message: { type: 'string' } },
          required: %w[at message]
        }
      }
    },
    required: %w[type title status]
  }.freeze #: schema

  NO_CONTENT = Answer.new(status: '204', media_type: nil, schema: nil) #: Answer

  REDIRECT = Answer.new(status: '3XX', media_type: nil, schema: nil) #: Answer

  BYTES = Answer.new(status: '200', media_type: '*/*', schema: nil) #: Answer

  RACK = Answer.new(status: 'default', media_type: nil, schema: nil) #: Answer

  INVALID = Answer.new(status: '422', media_type: PROBLEM_TYPE, schema: PROBLEM) #: Answer

  REFUSED = [
    Answer.new(status: '413', media_type: PROBLEM_TYPE, schema: PROBLEM),
    Answer.new(status: '415', media_type: PROBLEM_TYPE, schema: PROBLEM)
  ].freeze #: Array[Answer]

  LOCATION = { location: { schema: { type: 'string' } } }.freeze #: Hash[Symbol, untyped]

  DESCRIPTIONS = {
    '200' => 'OK',
    '201' => 'Created',
    '204' => 'No Content',
    '3XX' => 'Redirect',
    **Skyward::API::Serializer::PROBLEMS.values.to_h { |problem| [problem.status.to_s, problem.title] },
    **Skyward::API::Assembly::Dispatcher::INPUT_TITLES.transform_keys(&:to_s),
    'default' => "A Rack response, whose status and content are known only when it's sent"
  }.freeze #: Hash[String, String]

  # @rbs endpoints: Array[Skyward::API::Routing::Router::Endpoint]
  # @rbs static: Skyward::API::Assembly::Static
  # @rbs document: ^() -> schema
  # @rbs return: String
  def json(endpoints, static:, document:)
    served = served(endpoints, static)
    raise Skyward::Core::BootError, served if served

    JSON.generate(document.call)
  end

  # @rbs endpoints: Array[Skyward::API::Routing::Router::Endpoint]
  # @rbs title: String
  # @rbs version: String
  # @rbs description: String?
  # @rbs schema_names: Hash[Class, String]
  # @rbs return: schema
  def document(endpoints, title:, version:, description:, schema_names:)
    types = endpoints.flat_map { |endpoint| types(endpoint).flat_map { |type| named(type) } }.uniq
    names = operation_ids(endpoints) || names(types, schema_names)
    case names
    when String then raise Skyward::Core::BootError, names
    else assembled(endpoints, types, { title:, version:, description: }.compact, names)
    end
  end

  private

  # @rbs endpoint: Skyward::API::Routing::Router::Endpoint
  # @rbs return: Array[Skyward::Core::Types::t]
  def types(endpoint)
    returned = endpoint.returns.filter_map do |member|
      case member
      when Skyward::API::Routing::Router::Created, Skyward::API::Routing::Router::Events then member.type
      when Skyward::API::Routing::Router::Response, Skyward::API::Routing::Router::Rack,
           Skyward::API::Routing::Router::Bytes then nil
      else member
      end
    end
    endpoint.keywords.map(&:type) + returned
  end

  # @rbs type: Skyward::Core::Types::t
  # @rbs return: Array[Skyward::Core::Types::Named]
  def named(type)
    case type
    when Skyward::Core::Types::Nullable, Skyward::Core::Types::ArrayOf then named(type.type)
    when Skyward::Core::Types::Named then [type, *type.klass.fields.flat_map { |field| named(field.type) }]
    when Skyward::Core::Types::Partial then type.klass.fields.flat_map { |field| named(field.type) }
    when Skyward::Core::Types::Union then type.types.flat_map { |member| named(member) }
    else []
    end
  end

  # @rbs endpoints: Array[Skyward::API::Routing::Router::Endpoint]
  # @rbs static: Skyward::API::Assembly::Static
  # @rbs return: String?
  def served(endpoints, static)
    SERVED.lazy.filter_map { |at, serves| taken(at, serves, endpoints, static) }.first
  end

  # @rbs at: String
  # @rbs serves: String
  # @rbs endpoints: Array[Skyward::API::Routing::Router::Endpoint]
  # @rbs static: Skyward::API::Assembly::Static
  # @rbs return: String?
  def taken(at, serves, endpoints, static)
    routed = endpoints.find { |endpoint| path(endpoint.pattern) == at }
    if routed
      return "#{routed.label}\n  With docs: true, #{at} serves #{serves}. Change the route's path, or leave out docs:."
    end

    file = static.file(at)
    return unless file

    "static serves #{file} at #{at}, where docs: true serves #{serves}. Move the file, or leave out docs:."
  end

  # @rbs endpoints: Array[Skyward::API::Routing::Router::Endpoint]
  # @rbs return: String?
  def operation_ids(endpoints)
    id, same = endpoints.group_by { |endpoint| operation_id(endpoint) }.find { |_, shared| shared.size > 1 }
    return unless same

    first = same.fetch(0)
    second = same.fetch(1)
    "#{second.label}\n  Its OpenAPI operation ID, #{id}, is #{first.label}'s too, " \
      'but each operation needs its own. With docs: true, route each method once, and mount each class once.'
  end

  # @rbs types: Array[Skyward::Core::Types::Named]
  # @rbs schema_names: Hash[Class, String]
  # @rbs return: Hash[Class, String] | String
  def names(types, schema_names)
    chosen = types.to_h { |type| [type.klass, schema_names.fetch(type.klass) { dotted(type.klass.name.to_s) }] }
    invalid, name = chosen.find { |_, named| !COMPONENT_NAME.match?(named) }
    if invalid
      return "#{invalid}'s schema name, #{name.inspect}, isn't one OpenAPI allows: use only letters, digits, " \
             '., - and _. Name it with Skyward.app(schema_names:).'
    end

    taken = [['Problem', "Skyward API's problem+json"], *chosen.map { |klass, named| [named, klass.to_s] }]
    same = taken.group_by(&:first).values.find { |shared| shared.size > 1 }
    return chosen unless same

    (name, first), (_, second) = same.fetch(0), same.fetch(1)
    "#{first} and #{second} both have the schema name #{name}, but each schema needs its own. " \
      'Name one of them with Skyward.app(schema_names:).'
  end

  # @rbs endpoints: Array[Skyward::API::Routing::Router::Endpoint]
  # @rbs types: Array[Skyward::Core::Types::Named]
  # @rbs info: Hash[Symbol, String]
  # @rbs names: Hash[Class, String]
  # @rbs return: schema
  def assembled(endpoints, types, info, names)
    {
      openapi: '3.1.0',
      info:,
      tags: endpoints.uniq { |endpoint| endpoint.api.class }.map do |endpoint|
        { name: tag(endpoint), description: endpoint.api.class.class_description }.compact
      end,
      paths: endpoints.group_by { |endpoint| path(endpoint.pattern) }.transform_values do |routed|
        routed.to_h { |endpoint| [endpoint.verb.downcase, operation(endpoint, names)] }
      end,
      components: { schemas: components(endpoints, types, names) }
    }
  end

  # @rbs endpoint: Skyward::API::Routing::Router::Endpoint
  # @rbs names: Hash[Class, String]
  # @rbs return: schema
  def operation(endpoint, names)
    bodies, others = endpoint.keywords.partition { |keyword| keyword.source == :body }
    body = bodies.first
    parameters = others.map { |keyword| parameter(keyword, names) }
    {
      tags: [tag(endpoint)],
      summary: endpoint.summary,
      description: endpoint.description,
      operationId: operation_id(endpoint),
      parameters: (parameters unless parameters.empty?),
      requestBody: (request_body(body, names) if body),
      responses: responses(endpoint, body, names)
    }.compact
  end

  # @rbs keyword: Skyward::API::Routing::Router::Keyword
  # @rbs names: Hash[Class, String]
  # @rbs return: schema
  def parameter(keyword, names)
    field = keyword.field
    parameter = { name: keyword.name, in: keyword.source }
    return { **parameter, required: true, schema: schema(keyword.type, :request, names) } unless field

    type = Skyward::Core::Types.present(field.type)
    written = type == UNTYPED_TYPE ? SCALARS.fetch(:string) : schema(type, :request, names)
    {
      **parameter,
      description: field.description,
      required: Skyward::Core::Types.required?(field.type, field.default),
      schema: written.merge(limits(field), values(field, :request))
    }.compact
  end

  # @rbs keyword: Skyward::API::Routing::Router::Keyword
  # @rbs names: Hash[Class, String]
  # @rbs return: schema
  def request_body(keyword, names)
    {
      required: Skyward::Core::Types.required?(keyword.type, nil),
      content: { JSON_TYPE => { schema: schema(keyword.type, :request, names) } }
    }
  end

  # @rbs endpoint: Skyward::API::Routing::Router::Endpoint
  # @rbs body: Skyward::API::Routing::Router::Keyword?
  # @rbs names: Hash[Class, String]
  # @rbs return: Hash[String, schema]
  def responses(endpoint, body, names)
    answers = [
      *(endpoint.returns + turned_away(endpoint)).map { |member| answer(member, names) },
      *([INVALID] if endpoint.keywords.any? { |keyword| keyword.source != :path }),
      *(REFUSED if body)
    ] #: Array[Answer]
    answers.group_by(&:status).sort_by(&:first).to_h { |status, same| [status, response(status, same)] }
  end

  # @rbs endpoint: Skyward::API::Routing::Router::Endpoint
  # @rbs return: Array[Skyward::API::Routing::Router::Response]
  def turned_away(endpoint)
    providers = endpoint.hooks.flat_map(&:providers) + endpoint.providers
    endpoint.hooks.flat_map(&:responses) + providers.flat_map(&:responses)
  end

  # @rbs member: Skyward::API::Routing::Router::returned
  # @rbs names: Hash[Class, String]
  # @rbs return: Answer
  def answer(member, names)
    case member
    when Skyward::API::Routing::Router::Created
      Answer.new(status: '201', media_type: JSON_TYPE, schema: schema(member.type, :response, names))
    when Skyward::API::Routing::Router::Events
      Answer.new(status: '200', media_type: 'text/event-stream', schema: schema(member.type, :response, names))
    when Skyward::API::Routing::Router::Bytes then BYTES
    when Skyward::API::Routing::Router::Response then response_value(member.klass)
    when Skyward::API::Routing::Router::Rack then RACK
    else Answer.new(status: '200', media_type: JSON_TYPE, schema: schema(member, :response, names))
    end
  end

  # @rbs klass: Class
  # @rbs return: Answer
  def response_value(klass)
    problem = Skyward::API::Serializer::PROBLEMS.fetch(klass, nil)
    if problem then Answer.new(status: problem.status.to_s, media_type: PROBLEM_TYPE, schema: PROBLEM)
    elsif klass == Skyward::API::Responses::Redirect then REDIRECT
    else NO_CONTENT
    end
  end

  # @rbs status: String
  # @rbs answers: Array[Answer]
  # @rbs return: schema
  def response(status, answers)
    base = { description: DESCRIPTIONS.fetch(status) }
    content = answers.select(&:media_type).group_by(&:media_type).transform_values do |same|
      media(same.filter_map(&:schema).uniq)
    end
    if content.any? then { **base, content: }
    elsif status == REDIRECT.status then { **base, headers: LOCATION }
    else base
    end
  end

  # @rbs schemas: Array[schema]
  # @rbs return: schema
  def media(schemas)
    case schemas.size
    when 0 then {}
    when 1 then { schema: schemas.fetch(0) }
    else { schema: { anyOf: schemas } }
    end
  end

  # @rbs endpoints: Array[Skyward::API::Routing::Router::Endpoint]
  # @rbs types: Array[Skyward::Core::Types::Named]
  # @rbs names: Hash[Class, String]
  # @rbs return: Hash[String, schema]
  def components(endpoints, types, names)
    requested = endpoints.flat_map { |endpoint| endpoint.keywords.flat_map { |keyword| named(keyword.type) } }
    types.to_h do |type|
      [names.fetch(type.klass), object(type.klass.fields, requested.include?(type) ? :request : :response, names)]
    end.merge('Problem' => PROBLEM_SCHEMA).sort_by(&:first).to_h
  end

  # @rbs type: Skyward::Core::Types::t
  # @rbs form: form
  # @rbs names: Hash[Class, String]
  # @rbs return: schema
  def schema(type, form, names)
    case type
    when Skyward::Core::Types::Scalar then SCALARS.fetch(type.name)
    when Skyward::Core::Types::Enum then enum(type.values)
    when Skyward::Core::Types::Nullable then nullable(schema(type.type, form, names))
    when Skyward::Core::Types::ArrayOf then { type: 'array', items: schema(type.type, form, names) }
    when Skyward::Core::Types::Named then { '$ref': "#/components/schemas/#{names.fetch(type.klass)}" }
    when Skyward::Core::Types::Partial then object(type.klass.fields, :partial, names)
    else { anyOf: type.types.map { |member| schema(member, form, names) } }
    end
  end

  # @rbs values: Array[Symbol | String | Integer]
  # @rbs return: schema
  def enum(values)
    values.all?(Integer) ? { type: 'integer', enum: values } : { type: 'string', enum: values.map(&:to_s) }
  end

  # @rbs schema: schema
  # @rbs return: schema
  def nullable(schema)
    type = schema[:type]
    type.is_a?(String) && !schema.key?(:enum) ? schema.merge(type: [type, 'null']) : { anyOf: [schema, NULL] }
  end

  # @rbs fields: Array[Skyward::Core::Types::Field]
  # @rbs form: form
  # @rbs names: Hash[Class, String]
  # @rbs return: schema
  def object(fields, form, names)
    {
      type: 'object',
      properties: fields.to_h { |field| [field.name, property(field, form, names)] },
      required: (fields.filter_map { |field| field.name if required?(field, form) } unless form == :partial)
    }.compact
  end

  # @rbs field: Skyward::Core::Types::Field
  # @rbs form: form
  # @rbs names: Hash[Class, String]
  # @rbs return: schema
  def property(field, form, names)
    {
      **schema(field.type, form, names),
      description: field.description,
      **limits(field),
      **values(field, form)
    }.compact
  end

  # @rbs field: Skyward::Core::Types::Field
  # @rbs return: schema
  def limits(field)
    none = {} #: schema
    type = Skyward::Core::Types.present(field.type)
    case type
    when Skyward::Core::Types::ArrayOf then { minItems: field.length&.begin, maxItems: field.length&.end }.compact
    when BYTES_TYPE
      { minLength: field.length&.begin, maxLength: field.length&.end }.compact.transform_values { |size| base64(size) }
    when DECIMAL_TYPE then none
    else
      {
        minLength: field.length&.begin,
        maxLength: field.length&.end,
        minimum: field.range&.begin,
        maximum: field.range&.end
      }.compact
    end
  end

  # @rbs size: Integer
  # @rbs return: Integer
  def base64(size) = 4 * size.ceildiv(3)

  # @rbs field: Skyward::Core::Types::Field
  # @rbs form: form
  # @rbs return: schema
  def values(field, form)
    writer = Skyward::API::Serializer::Writers.writer(field.type)
    default = field.default
    example = field.example
    {
      default: (writer.write.call(default) unless default.nil? || form != :request),
      examples: ([writer.write.call(example)] unless example.nil?)
    }.compact
  end

  # @rbs field: Skyward::Core::Types::Field
  # @rbs form: form
  # @rbs return: bool
  def required?(field, form) = form == :response || Skyward::Core::Types.required?(field.type, field.default)

  # @rbs pattern: Array[String | Symbol]
  # @rbs return: String
  def path(pattern) = pattern.map { |part| part.is_a?(Symbol) ? "{#{part}}" : part }.join('/')

  # @rbs endpoint: Skyward::API::Routing::Router::Endpoint
  # @rbs return: String
  def tag(endpoint) = dotted(endpoint.api.class.name)

  # @rbs endpoint: Skyward::API::Routing::Router::Endpoint
  # @rbs return: String
  def operation_id(endpoint) = "#{tag(endpoint)}_#{endpoint.to}"

  # @rbs name: String
  # @rbs return: String
  def dotted(name) = name.gsub('::', '.')
end
