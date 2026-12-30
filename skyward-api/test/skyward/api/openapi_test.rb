# frozen_string_literal: true

require 'json'
require 'json_schemer'
require 'test_helper'
require 'tmpdir'
require_relative '../../fixtures/endpoints/endpoint_records'

module OpenAPIFixtures
  Todo = Skyward.data do
    field :id, :integer, description: 'The ID.'
    field :title, :string, description: 'What needs doing.'
  end

  Draft = Skyward.data do
    pick Todo, :title
    field :note, nullable(:string), description: 'Anything else.'
  end

  List = Skyward.data do
    field :todos, [Draft], description: 'The todos.'
  end

  Holder = Skyward.data do
    field :list, nullable(List), description: 'The list.'
  end

  class Todos < Skyward::API
    description 'Things to do.'
  end

  class Users < Skyward::API
  end

  Admin = Module.new

  class Admin::Todos < Skyward::API
  end
end

describe Skyward::API::OpenAPI do
  include EndpointRecords

  words = Object.new.extend(Skyward::Core::Types::Words)
  types = Skyward::Core::Types
  integer = types.read(:integer)
  string = types.read(:string)
  todo = types.read(OpenAPIFixtures::Todo)
  draft = types.read(OpenAPIFixtures::Draft)
  list = types.read(OpenAPIFixtures::List)
  todo_ref = { '$ref' => '#/components/schemas/OpenAPIFixtures.Todo' }
  problem_ref = { '$ref' => '#/components/schemas/Problem' }

  def endpoint(to, api: OpenAPIFixtures::Todos.new, path: ['', 'todos'], **) = super

  def json(
    *endpoints,
    static: Skyward::API::Assembly::Static.new([]),
    title: 'API',
    version: '0.1.0',
    description: nil,
    schema_names: {}
  )
    Skyward::API::OpenAPI.json(
      endpoints,
      static:,
      document: -> { Skyward::API::OpenAPI.document(endpoints, title:, version:, description:, schema_names:) }
    )
  end

  def document(*, **) = JSON.parse(json(*, **))

  def refusal(*, **) = assert_raises(Skyward::Core::BootError) { json(*, **) }.message

  def operation(*endpoints, path: '/todos', verb: 'get', **) = document(*endpoints, **).dig('paths', path, verb)

  def responses(*, **) = operation(*, **).fetch('responses')

  def returned(type) = responses(endpoint(:index, returns: [type])).dig('200', 'content', 'application/json', 'schema')

  def sent(type)
    body = endpoint(:create, verb: 'POST', keywords: [keyword(:body, :body, type)])
    operation(body, verb: 'post').fetch('requestBody')
  end

  def components(*, **) = document(*, **).dig('components', 'schemas')

  describe '.json' do
    describe 'refusing to boot' do
      it 'refuses a route at /openapi.json, where the document is served' do
        assert_equal "OpenAPIFixtures::Todos#docs (POST /openapi.json)\n  " \
                     'With docs: true, /openapi.json serves the OpenAPI document. ' \
                     "Change the route's path, or leave out docs:.",
                     refusal(endpoint(:docs, verb: 'POST', path: ['', 'openapi.json']))
      end

      it 'refuses a route at /openapi.json before building the document, which has problems of its own' do
        assert_match(
          %r{\AOpenAPIFixtures::Todos#docs \(GET /openapi\.json\)\n  With docs: true},
          refusal(endpoint(:docs, path: ['', 'openapi.json']), endpoint(:docs, path: ['', 'docs']))
        )
      end

      it 'refuses a static file at /openapi.json' do
        Dir.mktmpdir do |root|
          File.write(File.join(root, 'openapi.json'), '{}')
          static = Skyward::API::Assembly::Static.new(
            [
              Skyward::API::Assembly::Builder::Static.new(
                prefix: '/',
                from: root,
                cache_control: 'no-cache',
                fallback: nil
              )
            ]
          )

          assert_equal "static serves #{root}/openapi.json at /openapi.json, where docs: true serves the OpenAPI " \
                       'document. Move the file, or leave out docs:.',
                       refusal(endpoint(:index), static:)
        end
      end

      it 'refuses a route at /docs, where the API reference is served' do
        assert_equal "OpenAPIFixtures::Todos#docs (GET /docs)\n  " \
                     'With docs: true, /docs serves the API reference. ' \
                     "Change the route's path, or leave out docs:.",
                     refusal(endpoint(:docs, path: ['', 'docs']))
      end

      it 'refuses a static file at /docs' do
        Dir.mktmpdir do |root|
          File.write(File.join(root, 'docs'), '<h1>Docs</h1>')
          static = Skyward::API::Assembly::Static.new(
            [
              Skyward::API::Assembly::Builder::Static.new(
                prefix: '/',
                from: root,
                cache_control: 'no-cache',
                fallback: nil
              )
            ]
          )

          assert_equal "static serves #{root}/docs at /docs, where docs: true serves the API reference. " \
                       'Move the file, or leave out docs:.',
                       refusal(endpoint(:index), static:)
        end
      end

      it 'allows a path parameter where /openapi.json would be' do
        assert_includes document(endpoint(:show, path: ['', :id], keywords: [keyword(:id, :path, string)]))['paths'],
                        '/{id}'
      end

      it 'refuses two operations with the same ID' do
        assert_equal "OpenAPIFixtures::Todos#index (GET /todos/done)\n  " \
                     'Its OpenAPI operation ID, OpenAPIFixtures.Todos_index, is OpenAPIFixtures::Todos#index ' \
                     "(GET /todos)'s too, but each operation needs its own. " \
                     'With docs: true, route each method once, and mount each class once.',
                     refusal(endpoint(:index), endpoint(:index, path: ['', 'todos', 'done']))
      end

      it "refuses a schema name OpenAPI doesn't allow" do
        assert_equal "OpenAPIFixtures::Todo's schema name, \"To do\", isn't one OpenAPI allows: use only letters, " \
                     'digits, ., - and _. Name it with Skyward.app(schema_names:).',
                     refusal(endpoint(:index, returns: [todo]), schema_names: { OpenAPIFixtures::Todo => 'To do' })
      end

      it 'refuses two types with the same schema name' do
        names = { OpenAPIFixtures::Todo => 'Thing', OpenAPIFixtures::Draft => 'Thing' }

        assert_equal 'OpenAPIFixtures::Todo and OpenAPIFixtures::Draft both have the schema name Thing, ' \
                     'but each schema needs its own. Name one of them with Skyward.app(schema_names:).',
                     refusal(endpoint(:index, returns: [todo, draft]), schema_names: names)
      end

      it "refuses a type named Problem, which is Skyward API's" do
        assert_match(
          /\ASkyward API's problem\+json and OpenAPIFixtures::Todo both have the schema name Problem/,
          refusal(endpoint(:index, returns: [todo]), schema_names: { OpenAPIFixtures::Todo => 'Problem' })
        )
      end
    end

    it 'writes the same JSON for the same app' do
      build = -> { json(endpoint(:index, returns: [list, todo]), endpoint(:show, path: ['', 'todos', :id])) }

      assert_equal build.call, build.call
    end

    it "is an OpenAPI 3.1 document with the info it's given" do
      written = document(endpoint(:index), title: 'Todos', version: '1.0.0', description: 'Lists of things.')

      assert_equal(
        ['3.1.0', { 'title' => 'Todos', 'version' => '1.0.0', 'description' => 'Lists of things.' }],
        written.values_at('openapi', 'info')
      )
    end

    it 'leaves the description out of info when it has none' do
      assert_equal({ 'title' => 'API', 'version' => '0.1.0' }, document(endpoint(:index))['info'])
    end

    it 'has a tag for each class, in mount order, with its description when it has one' do
      users = OpenAPIFixtures::Users.new
      written = document(endpoint(:index), endpoint(:index, path: ['', 'users'], api: users), endpoint(:show))

      assert_equal [{ 'name' => 'OpenAPIFixtures.Todos', 'description' => 'Things to do.' },
                    { 'name' => 'OpenAPIFixtures.Users' }],
                   written['tags']
    end

    describe 'paths' do
      it 'writes a path parameter in braces' do
        show = endpoint(:show, path: ['', 'todos', :id], keywords: [keyword(:id, :path, string)])

        assert_equal ['/todos/{id}'], document(show)['paths'].keys
      end

      it 'writes the root path as /' do
        assert_equal ['/'], document(endpoint(:index, path: ['', '']))['paths'].keys
      end

      it "puts each method's operation on a path under its verb, in lowercase" do
        written = document(endpoint(:index), endpoint(:create, verb: 'POST'))

        assert_equal %w[get post], written.dig('paths', '/todos').keys
      end
    end

    describe 'an operation' do
      it 'is tagged with its class and identified by its class and method, with :: as .' do
        written = operation(endpoint(:index, api: OpenAPIFixtures::Admin::Todos.new))

        assert_equal [['OpenAPIFixtures.Admin.Todos'], 'OpenAPIFixtures.Admin.Todos_index'],
                     written.values_at('tags', 'operationId')
      end

      it "has the route's summary and description" do
        written = operation(endpoint(:index, summary: 'List todos.', description: 'Newest *first*.'))

        assert_equal ['List todos.', 'Newest *first*.'], written.values_at('summary', 'description')
      end

      it "leaves out a summary, a description, parameters and a request body it doesn't have" do
        assert_equal %w[tags operationId responses], operation(endpoint(:index)).keys
      end
    end

    describe 'parameters' do
      let(:id) { keyword(:id, :path, Skyward::Core::Types.read(:string)) }

      def parameters(*keywords)
        operation(endpoint(:show, path: ['', 'todos', :id], keywords:), path: '/todos/{id}').fetch('parameters')
      end

      it 'takes a path parameter as a required string' do
        assert_equal [{ 'name' => 'id', 'in' => 'path', 'required' => true, 'schema' => { 'type' => 'string' } }],
                     parameters(id)
      end

      it "takes a field from the query with its description, required when it's neither nullable nor has a default" do
        assert_equal(
          {
            'name' => 'limit',
            'in' => 'query',
            'description' => 'A field.',
            'required' => true,
            'schema' => { 'type' => 'integer' }
          },
          parameters(id, query(:limit, :integer)).last
        )
      end

      it "leaves out a description the field doesn't have" do
        assert_equal %w[name in required schema], parameters(id, query(:limit, :integer, description: nil)).last.keys
      end

      it "writes a field's default, limits and example in its schema, and doesn't require it" do
        written = parameters(id, query(:limit, :integer, default: 50, range: 1..200, example: 10)).last

        assert_equal(
          [false, { 'type' => 'integer', 'default' => 50, 'minimum' => 1, 'maximum' => 200, 'examples' => [10] }],
          written.values_at('required', 'schema')
        )
      end

      it "doesn't require a nullable field, and leaves null out of its schema" do
        assert_equal [false, { 'type' => 'string' }],
                     parameters(id, query(:done, words.nullable(:string))).last.values_at('required', 'schema')
      end

      it 'writes an untyped field as a string' do
        assert_equal(
          { 'type' => 'string' },
          parameters(id, query(:done, words.nullable(:untyped))).last.fetch('schema')
        )
      end
    end

    describe 'the request body' do
      it 'takes body: as a required JSON body of its type' do
        assert_equal(
          { 'required' => true, 'content' => { 'application/json' => { 'schema' => todo_ref } } },
          sent(todo)
        )
      end

      it "doesn't require a nullable body, which may be null" do
        written = sent(types::Nullable.new(type: todo))

        assert_equal [false, { 'anyOf' => [todo_ref, { 'type' => 'null' }] }],
                     [written['required'], written.dig('content', 'application/json', 'schema')]
      end
    end

    describe 'responses' do
      def content(type, schema) = { type => { 'schema' => schema } }

      def response(klass) = Skyward::API::Routing::Router::Response.new(klass:)

      def provider(name, *klasses)
        responses = klasses.map { |klass| response(klass) }
        serializer = Skyward::API::Serializer.new(responses, label: '')
        Skyward::API::Routing::Router::Provider.new(
          name:,
          callable: lambda { |_request|
          },
          value: nil,
          responses:,
          serializer:
        )
      end

      it "adds each provider's responses to the endpoint's, sharing a response where they share a status" do
        providers = [
          provider(:current_user, Skyward::API::Responses::Unauthorized),
          provider(:admin, Skyward::API::Responses::Unauthorized, Skyward::API::Responses::Forbidden)
        ]
        not_found = Skyward::API::Routing::Router::Response.new(klass: Skyward::API::Responses::NotFound)
        written = responses(endpoint(:index, providers:, returns: [todo, not_found]))

        assert_equal [%w[200 401 403 404], content('application/problem+json', problem_ref)],
                     [written.keys, written.dig('401', 'content')]
      end

      it "adds each hook's responses to the endpoint's, with those of the providers it asks for" do
        member = Skyward::API::Routing::Router::Hook.new(
          callable: ->(current_user:) {},
          keywords: [:current_user],
          providers: [provider(:current_user, Skyward::API::Responses::Unauthorized)],
          responses: [response(Skyward::API::Responses::Forbidden)],
          serializer: Skyward::API::Serializer.new([], label: '')
        )

        assert_equal %w[200 401 403], responses(endpoint(:index, hooks: [member], returns: [todo])).keys
      end

      it 'adds a 422 to an endpoint with inputs, sharing the Problem schema with a returned 422' do
        unprocessable = Skyward::API::Routing::Router::Response.new(klass: Skyward::API::Responses::Unprocessable)
        written = responses(endpoint(:index, keywords: [query(:limit, :integer)], returns: [unprocessable]))

        assert_equal(
          { 'description' => 'Unprocessable Content', 'content' => content('application/problem+json', problem_ref) },
          written['422']
        )
      end

      it 'adds no 422 to an endpoint with only path parameters' do
        show = endpoint(:show, path: ['', 'todos', :id], keywords: [keyword(:id, :path, string)])

        refute_includes responses(show, path: '/todos/{id}').keys, '422'
      end

      it 'adds a 413 and a 415 to an endpoint that takes body:' do
        written = responses(endpoint(:create, verb: 'POST', keywords: [keyword(:body, :body, todo)]), verb: 'post')

        assert_equal [%w[413 415 422], ['Content Too Large', 'Unsupported Media Type']],
                     [written.keys, written.values_at('413', '415').map { |response| response['description'] }]
      end

      it 'orders the responses by status' do
        returns = [
          Skyward::API::Routing::Router::Rack.new,
          Skyward::API::Routing::Router::Response.new(klass: Skyward::API::Responses::NotFound),
          Skyward::API::Routing::Router::Response.new(klass: Skyward::API::Responses::Redirect),
          Skyward::API::Routing::Router::Response.new(klass: Skyward::API::Responses::NoContent),
          Skyward::API::Routing::Router::Created.new(type: todo),
          todo
        ]

        assert_equal %w[200 201 204 3XX 404 default], responses(endpoint(:index, returns:)).keys
      end

      it 'answers Created[T] with a 201 JSON response of T' do
        created = Skyward::API::Routing::Router::Created.new(type: todo)

        assert_equal(
          { '201' => { 'description' => 'Created', 'content' => content('application/json', todo_ref) } },
          responses(endpoint(:index, returns: [created]))
        )
      end

      it 'answers Events[T] with a 200 event stream of T' do
        events = Skyward::API::Routing::Router::Events.new(type: todo)

        assert_equal(
          { '200' => { 'description' => 'OK', 'content' => content('text/event-stream', todo_ref) } },
          responses(endpoint(:index, returns: [events]))
        )
      end

      it 'answers Bytes with a 200 of any content type and no schema' do
        assert_equal(
          { '200' => { 'description' => 'OK', 'content' => { '*/*' => {} } } },
          responses(endpoint(:index, returns: [Skyward::API::Routing::Router::Bytes.new]))
        )
      end

      it 'answers a problem with its status and the Problem schema as problem+json' do
        not_found = Skyward::API::Routing::Router::Response.new(klass: Skyward::API::Responses::NotFound)

        assert_equal(
          { '404' => { 'description' => 'Not Found', 'content' => content('application/problem+json', problem_ref) } },
          responses(endpoint(:index, returns: [not_found]))
        )
      end

      it 'answers Redirect with any 3XX status and a location header' do
        redirect = Skyward::API::Routing::Router::Response.new(klass: Skyward::API::Responses::Redirect)
        location = { 'location' => { 'schema' => { 'type' => 'string' } } }

        assert_equal(
          { '3XX' => { 'description' => 'Redirect', 'headers' => location } },
          responses(endpoint(:index, returns: [redirect]))
        )
      end

      it 'answers NoContent with a 204 and no content' do
        no_content = Skyward::API::Routing::Router::Response.new(klass: Skyward::API::Responses::NoContent)

        assert_equal({ '204' => { 'description' => 'No Content' } }, responses(endpoint(:index, returns: [no_content])))
      end

      it 'answers a Rack triple with a default response and no schema' do
        description = "A Rack response, whose status and content are known only when it's sent"

        assert_equal(
          { 'default' => { 'description' => description } },
          responses(endpoint(:index, returns: [Skyward::API::Routing::Router::Rack.new]))
        )
      end

      it 'answers a plain type with a 200 JSON response' do
        assert_equal(
          { '200' => { 'description' => 'OK', 'content' => content('application/json', todo_ref) } },
          responses(endpoint(:index, returns: [todo]))
        )
      end

      it 'answers untyped with a 200 of any value' do
        assert_equal(
          { '200' => { 'description' => 'OK', 'content' => content('application/json', {}) } },
          responses(endpoint(:index, returns: [types.read(:untyped)]))
        )
      end

      it 'gives members that share a status one response, with the content of each media type' do
        events = Skyward::API::Routing::Router::Events.new(type: draft)
        written = responses(endpoint(:index, returns: [todo, events, Skyward::API::Routing::Router::Bytes.new]))

        assert_equal(
          {
            **content('application/json', todo_ref),
            **content('text/event-stream', { '$ref' => '#/components/schemas/OpenAPIFixtures.Draft' }),
            '*/*' => {}
          },
          written.dig('200', 'content')
        )
      end

      it 'accepts a response that matches more than one schema for the same status and media type' do
        written = responses(endpoint(:index, returns: [integer, types.read(:float)]))

        assert_equal(
          { 'anyOf' => [{ 'type' => 'integer' }, { 'type' => 'number' }] },
          written.dig('200', 'content', 'application/json', 'schema')
        )
      end
    end

    describe 'components' do
      it "always has the Problem schema, of RFC 9457 problem+json and a 422's errors" do
        problem = components(endpoint(:index)).fetch('Problem')

        assert_equal [%w[type title status], %w[type title status detail errors]],
                     [problem['required'], problem['properties'].keys]
      end

      it 'names a class by its constant path, with :: as .' do
        assert_equal(
          {
            'type' => 'object',
            'properties' => {
              'id' => { 'type' => 'integer', 'description' => 'The ID.' },
              'title' => { 'type' => 'string', 'description' => 'What needs doing.' }
            },
            'required' => %w[id title]
          },
          components(endpoint(:index, returns: [todo])).fetch('OpenAPIFixtures.Todo')
        )
      end

      it "names a class by schema_names: when it's given one, wherever it's referred to" do
        written = document(endpoint(:index, returns: [todo]), schema_names: { OpenAPIFixtures::Todo => 'Todo' })

        assert_equal [%w[Problem Todo], { '$ref' => '#/components/schemas/Todo' }],
                     [written.dig('components', 'schemas').keys,
                      written.dig(
                        'paths',
                        '/todos',
                        'get',
                        'responses',
                        '200',
                        'content',
                        'application/json',
                        'schema'
                      )]
      end

      it 'has each class reached through arrays, unions, nullables, partials and other classes, by name' do
        returned = words.any_of([OpenAPIFixtures::Holder.partial], :integer)
        created = Skyward::API::Routing::Router::Created.new(type: todo)
        written = components(endpoint(:index, returns: [returned, created]))

        assert_equal %w[OpenAPIFixtures.Draft OpenAPIFixtures.List OpenAPIFixtures.Todo Problem], written.keys
      end

      it 'requires a nullable field of a class used only in responses' do
        assert_equal %w[title note],
                     components(endpoint(:index, returns: [draft])).dig('OpenAPIFixtures.Draft', 'required')
      end

      it "doesn't require a nullable field of a class used in a request, even inside another" do
        create = endpoint(:create, verb: 'POST', keywords: [keyword(:body, :body, list)], returns: [draft])

        assert_equal ['title'], components(create).dig('OpenAPIFixtures.Draft', 'required')
      end
    end

    describe 'schemas' do
      it 'maps each scalar' do
        assert_equal(
          {
            string: { 'type' => 'string' },
            integer: { 'type' => 'integer' },
            float: { 'type' => 'number' },
            decimal: { 'type' => 'string', 'format' => 'decimal' },
            boolean: { 'type' => 'boolean' },
            date: { 'type' => 'string', 'format' => 'date' },
            time: { 'type' => 'string', 'format' => 'date-time' },
            uuid: { 'type' => 'string', 'format' => 'uuid' },
            bytes: { 'type' => 'string', 'contentEncoding' => 'base64' },
            int32: { 'type' => 'integer', 'format' => 'int32' },
            int16: { 'type' => 'integer', 'format' => 'int16' },
            json: { 'type' => 'object' },
            untyped: {}
          },
          types::CLASSES.keys.to_h { |name| [name, returned(types.read(name))] }
        )
      end

      it 'maps an enum to its names' do
        assert_equal({ 'type' => 'string', 'enum' => %w[low high] }, returned(words.enum(:low, :high)))
      end

      it 'maps an enum of Integers to its values' do
        assert_equal({ 'type' => 'integer', 'enum' => [12, 24] }, returned(words.enum(12, 24)))
      end

      it 'makes a nullable type null too, keeping its format' do
        assert_equal({ 'type' => %w[string null], 'format' => 'date' }, returned(words.nullable(:date)))
      end

      it 'makes a nullable enum null too, with anyOf' do
        assert_equal(
          { 'anyOf' => [{ 'type' => 'string', 'enum' => %w[low high] }, { 'type' => 'null' }] },
          returned(words.nullable(words.enum(:low, :high)))
        )
      end

      it 'maps an array to its items' do
        assert_equal({ 'type' => 'array', 'items' => { 'type' => 'integer' } }, returned(types.read([:integer])))
      end

      it 'refers to a data class by its component' do
        assert_equal todo_ref, returned(todo)
      end

      it 'accepts a request body that matches both members of a union' do
        assert_equal(
          { 'anyOf' => [{ 'type' => 'integer' }, { 'type' => 'number' }] },
          sent(words.any_of(:integer, :float)).dig('content', 'application/json', 'schema')
        )
      end

      it 'maps a union to anyOf its members' do
        assert_equal(
          { 'anyOf' => [{ 'type' => 'integer' }, todo_ref] },
          returned(words.any_of(:integer, OpenAPIFixtures::Todo))
        )
      end

      it 'maps a partial data class to an inline object that requires nothing and has no defaults' do
        flags = Skyward.data { field :done, :boolean, description: "Whether it's done.", default: false }

        assert_equal(
          {
            'type' => 'object',
            'properties' => { 'done' => { 'type' => 'boolean', 'description' => "Whether it's done." } }
          },
          sent(flags.partial).dig('content', 'application/json', 'schema')
        )
      end
    end

    describe 'a field' do
      def property(spec, form: :request, **)
        klass = Skyward.data { field :value, spec, description: 'A field.', ** }
        OpenAPIFixtures.const_set(:Held, klass)
        type = Skyward::Core::Types.read(klass)
        options = form == :request ? { keywords: [keyword(:body, :body, type)] } : { returns: [type] }
        components(endpoint(:index, **options)).dig('OpenAPIFixtures.Held', 'properties', 'value')
      ensure
        OpenAPIFixtures.send(:remove_const, :Held)
      end

      it 'has its description beside a reference to its class' do
        assert_equal({ **todo_ref, 'description' => 'A field.' }, property(OpenAPIFixtures::Todo))
      end

      it "leaves out a description it doesn't have" do
        assert_equal todo_ref, property(OpenAPIFixtures::Todo, description: nil)
      end

      it 'has the length of a string, and how many items a list has' do
        assert_equal(
          [{ 'minLength' => 1, 'maxLength' => 200 }, { 'maxItems' => 3 }, {}],
          [property(:string, length: 1..200), property([:string], length: ..3), property([:string])].map do |schema|
            schema.slice('minLength', 'maxLength', 'minItems', 'maxItems')
          end
        )
      end

      it 'has the length of the base64 that bytes are written as' do
        assert_equal(
          [{ 'minLength' => 4, 'maxLength' => 8 }, {}],
          [property(:bytes, length: 1..4), property(:bytes)].map { |schema| schema.slice('minLength', 'maxLength') }
        )
      end

      it "has the range of a number, except a decimal's" do
        assert_equal(
          [{ 'minimum' => 1 }, {}],
          [property(:integer, range: 1..), property(:decimal, range: 1..)].map do |schema|
            schema.slice('minimum')
          end
        )
      end

      it 'has its default and example as a request sends them' do
        written = property(:date, default: Date.new(2026, 1, 1), example: Date.new(2026, 2, 28))

        assert_equal ['2026-01-01', ['2026-02-28']], written.values_at('default', 'examples')
      end

      it 'has no default in a response' do
        refute_includes property(:integer, form: :response, default: 1).keys, 'default'
      end
    end

    it 'is valid against the OpenAPI 3.1 schema' do
      endpoints = [
        endpoint(
          :index,
          keywords: [query(:tags, [:string], default: [], length: ..5, example: %w[home])],
          returns: [types.read([todo]), types.read(:json), words.nullable(todo)],
          summary: 'List todos.'
        ),
        endpoint(
          :create,
          verb: 'POST',
          keywords: [keyword(:body, :body, list)],
          returns: [Skyward::API::Routing::Router::Created.new(type: draft),
                    Skyward::API::Routing::Router::Response.new(klass: Skyward::API::Responses::Conflict)]
        ),
        endpoint(:update, verb: 'PATCH', keywords: [keyword(:body, :body, OpenAPIFixtures::Draft.partial)]),
        endpoint(
          :show,
          path: ['', 'todos', :id],
          keywords: [keyword(:id, :path, string)],
          returns: [words.any_of(todo, words.enum(:gone)),
                    Skyward::API::Routing::Router::Response.new(klass: Skyward::API::Responses::Redirect),
                    Skyward::API::Routing::Router::Rack.new]
        )
      ]
      errors = JSONSchemer.openapi(document(*endpoints, description: 'Todos.')).validate.map { |error| error['error'] }

      assert_empty errors
    end
  end

  describe '.document' do
    def built(*endpoints)
      Skyward::API::OpenAPI.document(endpoints, title: 'API', version: '0.1.0', description: nil, schema_names: {})
    end

    it 'builds the document .json writes' do
      assert_equal document(endpoint(:index)), JSON.parse(JSON.generate(built(endpoint(:index))))
    end

    it 'allows a route at /openapi.json, which only a served document needs free' do
      assert_equal ['/openapi.json'], built(endpoint(:docs, path: ['', 'openapi.json']))[:paths].keys
    end

    it "refuses a document it can't build, such as one with two operations of one ID" do
      assert_raises_with_message(
        Skyward::Core::BootError,
        /Its OpenAPI operation ID, OpenAPIFixtures\.Todos_index, is/
      ) do
        built(endpoint(:index), endpoint(:index, path: ['', 'todos', 'done']))
      end
    end
  end
end
