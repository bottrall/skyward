# frozen_string_literal: true

require 'json_schemer'
require 'test_helper'
require 'rack'
require 'rack/cors'
require 'stringio'
require 'tmpdir'
require_relative '../../fixtures/boot/boot_fixtures'

describe Skyward::API::Functions do
  describe '#app' do
    recording_logger = Class.new do
      attr_reader :lines

      def initialize
        @lines = []
      end

      def info(message) = @lines << message
    end

    let(:fixtures) { File.expand_path('../../fixtures/boot', __dir__) }
    let(:signatures) { File.join(fixtures, 'sig') }

    let(:hello) { BootFixtures::Hello.new }
    let(:not_found) { { 'REQUEST_METHOD' => 'GET', 'PATH_INFO' => '/' } }

    def on_a_finished_thread(&) = Thread.new(&).value

    it 'requires a block' do
      assert_raises_with_message(ArgumentError, "Skyward.app needs a block that mounts the app's APIs") { Skyward.app }
    end

    it 'returns an app that serves what the block mounts' do
      app = Skyward.app(signatures:, logger: nil) { |builder| builder.mount hello, at: '/hello' }
      statuses = ['/hello/ruby', '/ruby'].map do |path|
        app.call({ 'REQUEST_METHOD' => 'GET', 'PATH_INFO' => path }).first
      end

      assert_equal [200, 404], statuses
    end

    it 'returns an app that serves the files the block declares' do
      Dir.mktmpdir do |root|
        File.write(File.join(root, 'hello.txt'), 'Hello')
        app = Skyward.app(signatures:, logger: nil) { |builder| builder.static '/', from: root }

        assert_equal ['Hello'], app.call({ 'REQUEST_METHOD' => 'GET', 'PATH_INFO' => '/hello.txt' }).last
      end
    end

    it 'returns an app that keeps the endpoints it booted' do
      app = Skyward.app(signatures:, logger: nil) { |builder| builder.mount hello, at: '/hello' }

      assert_equal([['GET', :greet]], app.endpoints.map { |endpoint| [endpoint.verb, endpoint.to] })
    end

    it 'freezes the builder once the block returns' do
      kept = nil
      Skyward.app(signatures:, logger: nil) { |builder| kept = builder }

      assert_predicate kept, :frozen?
    end

    it "reads signatures from sig/ in the current directory by default, with Skyward::API's own" do
      app = Dir.chdir(fixtures) { Skyward.app(logger: nil) { |builder| builder.mount hello } }

      assert_equal 200, app.call({ 'REQUEST_METHOD' => 'GET', 'PATH_INFO' => '/ruby' }).first
    end

    it 'returns an app that keeps no reader, so the signatures it loaded can be collected' do
      Dir.mktmpdir do |unshared_signatures|
        FileUtils.cp(File.join(signatures, 'boot_fixtures.rbs'), unshared_signatures)
        _app, loaded_id = on_a_finished_thread do
          app = Skyward.app(signatures: unshared_signatures, logger: nil) { |builder| builder.mount hello }
          [app, Skyward::Core::Signatures.load(unshared_signatures).object_id]
        end
        GC.start

        refute_equal loaded_id, Skyward::Core::Signatures.load(unshared_signatures).object_id
      end
    end

    it "boots the README's opening example, which has no signatures directory, and answers it" do
      response = nil
      capture_io do
        app = Dir.chdir(File.expand_path('../../fixtures/hello', __dir__)) { Rack::Builder.parse_file('config.ru') }
        response = Skyward::API::Test.client(app).get('/hello/ruby?shout=true')
      end

      assert_equal '{"message":"HELLO, RUBY"}', response.body
    end

    it "refuses to boot a route that doesn't fit its method" do
      assert_raises_with_message(Skyward::Core::BootError, %r{\ABootFixtures::Positional#show \(GET /:id\)\n}) do
        Skyward.app(signatures:, logger: nil) { |builder| builder.mount BootFixtures::Positional.new }
      end
    end

    it 'refuses to boot an untyped endpoint with strict: true' do
      assert_raises_with_message(
        Skyward::Core::BootError,
        %r{\ABootFixtures::Unsigned#greet \(GET /:name\)\n  It has no RBS signature}
      ) do
        Skyward.app(signatures:, logger: nil, strict: true) { |builder| builder.mount BootFixtures::Unsigned.new }
      end
    end

    describe 'SKYWARD_STRICT' do
      def with_strict(value)
        saved = ENV.fetch('SKYWARD_STRICT', nil)
        ENV['SKYWARD_STRICT'] = value
        yield
      ensure
        ENV['SKYWARD_STRICT'] = saved
      end

      def boot_unsigned = Skyward.app(signatures:, logger: nil) { |builder| builder.mount BootFixtures::Unsigned.new }

      it "turns strict mode on when it's 1, whatever strict: says" do
        with_strict('1') { assert_raises(Skyward::Core::BootError) { boot_unsigned } }
      end
    end

    describe 'docs' do
      def client(**options)
        app = Skyward.app(signatures:, logger: nil, **options) do |builder|
          builder.mount BootFixtures::Documented.new, at: '/todos'
          builder.mount hello, at: '/hello'
        end
        Skyward::API::Test.client(app)
      end

      it 'serves no OpenAPI document or API reference by default' do
        assert_equal [404, 404], [client.get('/openapi.json').status, client.get('/docs').status]
      end

      it "serves the app's OpenAPI document at /openapi.json with docs: true, valid against the OpenAPI 3.1 schema" do
        document = JSON.parse(client(docs: true).get('/openapi.json').body)
        errors = JSONSchemer.openapi(document).validate.map { |error| error['error'] }

        assert_equal [[], ['/todos', '/todos/{id}', '/todos/{id}/elsewhere', '/todos/{id}/export', '/hello/{name}']],
                     [errors, document['paths'].keys]
      end

      it 'titles the document API, version 0.1.0, by default' do
        assert_equal({ title: 'API', version: '0.1.0' }, client(docs: true).get('/openapi.json').json[:info])
      end

      it "takes the document's info and schema names from its options" do
        json = client(
          docs: true,
          title: 'Todos',
          version: '1.0.0',
          description: 'Lists of things.',
          schema_names: { BootFixtures::Draft => 'Draft' }
        ).get('/openapi.json').json

        assert_equal [{ title: 'Todos', version: '1.0.0', description: 'Lists of things.' }, true],
                     [json[:info], json.dig(:components, :schemas).key?(:Draft)]
      end

      it 'serves an API reference at /docs with docs: true, loading Scalar from jsDelivr by default' do
        response = client(docs: true, title: 'Todos').get('/docs')
        page = Skyward::API::OpenAPI::Docs.page(title: 'Todos', scalar_url: Skyward::API::OpenAPI::Docs::SCALAR_URL)

        assert_equal [200, 'text/html; charset=utf-8', page],
                     [response.status, response.headers['content-type'], response.body]
      end

      it 'loads Scalar for the API reference from scalar_url:' do
        assert_includes client(docs: true, scalar_url: '/scalar.js').get('/docs').body, '<script src="/scalar.js">'
      end

      it 'refuses to boot an app whose document has a problem' do
        assert_raises_with_message(
          Skyward::Core::BootError,
          /Its OpenAPI operation ID, BootFixtures\.Hello_greet, is/
        ) do
          Skyward.app(signatures:, logger: nil, docs: true) do |builder|
            builder.mount hello, at: '/hello'
            builder.mount hello, at: '/hi'
          end
        end
      end

      it 'builds the document when asked, without docs: true, from the same options' do
        app = Skyward.app(signatures:, logger: nil, title: 'Todos') { |builder| builder.mount hello, at: '/hello' }

        assert_equal [{ title: 'Todos', version: '0.1.0' }, ['/hello/{name}']],
                     [app.openapi[:info], app.openapi[:paths].keys]
      end

      it "boots without docs: true an app whose document has a problem, refusing only when it's asked for" do
        app = Skyward.app(signatures:, logger: nil) do |builder|
          builder.mount hello, at: '/hello'
          builder.mount hello, at: '/hi'
        end

        assert_raises(Skyward::Core::BootError) { app.openapi }
      end
    end

    describe 'inputs' do
      def client(**options)
        app = Skyward.app(signatures:, logger: nil, **options) { |builder| builder.mount BootFixtures::Todos.new }
        Skyward::API::Test.client(app)
      end

      let(:overhead) { '{"title":""}'.bytesize }

      it 'reads a body of up to 1 MiB by default' do
        assert_equal 200, client.post('/', json: { title: 'a' * (1_048_576 - overhead) }).status
      end

      it 'refuses a body over 1 MiB by default' do
        assert_equal 413, client.post('/', json: { title: 'a' * (1_048_576 - overhead + 1) }).status
      end

      it "refuses a body over the max_body_size it's given" do
        assert_equal 413, client(max_body_size: 10).post('/', json: { title: 'Ship it' }).status
      end
    end

    describe 'request:' do
      let(:client) do
        Skyward::API::Test.client(
          Skyward.app(signatures:, logger: nil) { |builder| builder.mount BootFixtures::Requesting.new }
        )
      end

      it "gives the endpoint the request's headers, cookies, IP and request ID" do
        headers = { 'Authorization' => 'Bearer abc', 'X-Forwarded-For' => '203.0.113.7', 'X-Request-Id' => 'abc-123' }
        response = client.get('/?request=x', headers:, cookies: { 'session' => 's3cret' })
        expected = { authorization: 'Bearer abc', session: 's3cret', ip: '203.0.113.7', request_id: 'abc-123' }

        assert_equal expected, response.json
      end
    end

    describe 'providers' do
      def client(**options)
        app = Skyward.app(signatures:, logger: nil, **options) do |builder|
          builder.provide :current_user, BootFixtures::CurrentUser.new
          builder.provide :tenant, ->(request) { request.headers['x-tenant'] }
          builder.mount BootFixtures::Authenticated.new
        end
        Skyward::API::Test.client(app)
      end

      it 'lets a mount require a provider the block provides after it' do
        app = Skyward.app(signatures:, logger: nil) do |builder|
          builder.mount BootFixtures::Authenticated.new, requires: :current_user
          builder.provide :current_user, BootFixtures::CurrentUser.new
        end

        assert_equal 401, Skyward::API::Test.client(app).get('/me').status
      end

      it 'answers an endpoint behind an authentication provider with its 401, without running it' do
        response = client.get('/me')

        assert_equal [401, 'Sign in first'], [response.status, response.json[:detail]]
      end

      it "gives the endpoint each provider's value for the request" do
        headers = { 'Authorization' => 'Bearer ada', 'X-Tenant' => 'acme' }

        assert_equal [{ id: 7, title: 'acme Ada' }], client.get('/todos?limit=7', headers:).json
      end

      it "answers 401 rather than 422 when the query doesn't fit as well" do
        assert_equal 401, client.get('/todos?limit=x').status
      end

      it "documents a typed provider's 401 on each endpoint asking for it, and no provided name as a parameter" do
        paths = JSON.parse(client(docs: true).get('/openapi.json').body)['paths']
        me = paths.dig('/me', 'get')
        index = paths.dig('/todos', 'get')

        assert_equal [%w[200 401], nil, %w[200 401 422], ['limit']],
                     [me['responses'].keys, me['parameters'], index['responses'].keys,
                      index['parameters'].map { |parameter| parameter['name'] }]
      end
    end

    describe 'answering by the return type' do
      let(:client) do
        Skyward::API::Test.client(
          Skyward.app(signatures:, logger: nil) do |builder|
            builder.mount BootFixtures::Responding.new
          end
        )
      end

      it 'writes only the fields the return type declares' do
        assert_equal({ id: 1, name: 'Ada' }, client.get('/users/1').json)
      end

      it 'answers a response value with its status' do
        response = client.get('/2')

        assert_equal [404, 'Todo 2 does not exist'], [response.status, response.json[:detail]]
      end

      it "answers a value that doesn't fit with a 500 that sends none of it" do
        response = client.get('/users/1/todo')

        assert_equal [500, false], [response.status, response.body.include?('Ada')]
      end

      describe 'with a Rack triple' do
        let(:client) do
          Skyward::API::Test.client(
            Skyward.app(signatures:, logger: nil) do |builder|
              builder.mount BootFixtures::Racking.new
            end
          )
        end

        it "streams the body it's given, with its status, its headers and the request ID" do
          response = client.get('/stream', headers: { 'X-Request-Id' => 'abc-123' })
          headers = { 'content-type' => 'text/plain', 'x-request-id' => 'abc-123' }

          assert_equal [200, headers, "first\nsecond\n"], [response.status, response.headers, response.body]
        end

        it 'answers an Array of three items as JSON when the return type is an Array' do
          response = client.get('/letters')

          assert_equal ['application/json', %w[a b c]], [response.headers['content-type'], response.json]
        end
      end

      describe 'with a Rack triple from an untyped endpoint' do
        let(:body) { StringIO.new('Hello') }
        let(:client) do
          Skyward::API::Test.client(
            Skyward.app(signatures:, logger: nil) do |builder|
              builder.mount BootFixtures::UnsignedRacking.new(body)
            end
          )
        end

        it 'sends it as given, with the request ID' do
          response = client.get('/', headers: { 'X-Request-Id' => 'abc-123' })
          headers = { 'content-type' => 'text/plain', 'x-request-id' => 'abc-123' }

          assert_equal [200, headers, 'Hello'], [response.status, response.headers, response.body]
        end

        it 'closes the body it drops for HEAD' do
          response = client.head('/')

          assert_equal ['', true], [response.body, body.closed?]
        end
      end
    end

    describe 'with middleware the block uses' do
      let(:response) do
        app = Skyward.app(signatures:, logger: nil) do |builder|
          builder.use Rack::Cors do
            allow do
              origins 'https://example.com'
              resource '*', methods: %i[get]
            end
          end
          builder.mount hello, at: '/hello'
        end
        headers = { 'Origin' => 'https://example.com', 'Access-Control-Request-Method' => 'GET' }
        Skyward::API::Test.client(app).options('/hello/ruby', headers:)
      end

      it 'runs the app inside the middleware' do
        assert_equal [200, 'https://example.com'], [response.status, response.headers['access-control-allow-origin']]
      end

      it 'runs the middleware inside the request ID' do
        assert_match(/\A\h{8}-\h{4}-4\h{3}-[89ab]\h{3}-\h{12}\z/, response.headers['x-request-id'])
      end
    end

    describe 'logging to standard output by default' do
      let(:logged) do
        responses = nil
        out, = capture_io do
          app = Skyward.app(signatures:) { |builder| builder.mount hello, at: '/hello' }
          responses = ['/hello/ruby', '/ruby'].map do |path|
            app.call({ 'REQUEST_METHOD' => 'GET', 'PATH_INFO' => path })
          end
        end
        {
          lines: out.lines.map { |line| JSON.parse(line, symbolize_names: true) },
          ids: responses.map { |(_status, headers)| headers['x-request-id'] }
        }
      end

      it 'logs each request as a JSON line with its request ID' do
        ids = logged[:ids]
        expected = [[200, '/hello/ruby', ids[0]], [404, '/ruby', ids[1]]]

        assert_equal(expected, logged[:lines].map { |line| line.values_at(:status, :path, :request_id) })
      end

      it 'logs the time in UTC to the millisecond' do
        assert_match(/\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z\z/, logged[:lines].first[:time])
      end

      it 'logs the duration as a Float' do
        assert_kind_of Float, logged[:lines].first[:duration_ms]
      end
    end

    describe 'given a logger' do
      let(:logger) { recording_logger.new }

      def served
        capture_io { Skyward.app(signatures:, logger:) { |builder| builder.mount hello }.call(not_found) }.first
      end

      it 'writes nothing to standard output' do
        assert_empty served
      end

      it "logs to the logger it's given instead" do
        served

        assert_equal([404], logger.lines.map { |line| JSON.parse(line).fetch('status') })
      end
    end

    it 'logs nothing given a nil logger' do
      out, = capture_io { Skyward.app(signatures:, logger: nil) { |builder| builder.mount hello }.call(not_found) }

      assert_empty out
    end

    it 'logs a request the middleware answers' do
      logger = recording_logger.new
      app = Skyward.app(signatures:, logger:) do |builder|
        builder.use Rack::Cors do
          allow do
            origins 'https://example.com'
            resource '*', methods: %i[get]
          end
        end
        builder.mount hello, at: '/hello'
      end
      headers = { 'Origin' => 'https://example.com', 'Access-Control-Request-Method' => 'GET' }
      Skyward::API::Test.client(app).options('/hello/ruby', headers:)
      line = JSON.parse(logger.lines.first, symbolize_names: true)

      assert_equal({ method: 'OPTIONS', path: '/hello/ruby', status: 200 }, line.slice(:method, :path, :status))
    end

    describe 'for a path no route matches' do
      let(:answered) do
        app = Skyward.app(signatures:, logger: nil) { |builder| builder.mount hello, at: '/hello' }
        app.call({ 'REQUEST_METHOD' => 'GET', 'PATH_INFO' => '/ruby' })
      end

      it 'answers a 404' do
        assert_equal 404, answered[0]
      end

      it 'answers even a 404 with a random UUID request ID' do
        assert_match(/\A\h{8}-\h{4}-4\h{3}-[89ab]\h{3}-\h{12}\z/, answered[1]['x-request-id'])
      end
    end

    describe 'when something raises' do
      let(:failing) { BootFixtures::Failing.new }
      let(:logger) { recording_logger.new }

      def lines = logger.lines.map { |line| JSON.parse(line, symbolize_names: true) }

      def with_env(rack_env, app_env = nil)
        saved = ENV.slice('RACK_ENV', 'APP_ENV')
        ENV.update('RACK_ENV' => rack_env, 'APP_ENV' => app_env)
        yield
      ensure
        ENV.update('RACK_ENV' => saved['RACK_ENV'], 'APP_ENV' => saved['APP_ENV'])
      end

      def get_failing(on_error: nil)
        app = Skyward.app(signatures:, logger:, on_error:) do |builder|
          yield builder if block_given?
          builder.mount failing
        end
        Skyward::API::Test.client(app).get('/', headers: { 'X-Request-Id' => 'abc-123' })
      end

      it 'answers a 500 with the request ID, and logs the exception before the request' do
        response = with_env(nil) { get_failing }
        problem = { type: 'about:blank', title: 'Internal Server Error', status: 500, request_id: 'abc-123' }
        logged = lines.map { |line| line.values_at(:level, :status, :request_id) }

        assert_equal [problem, [['error', nil, 'abc-123'], [nil, 500, 'abc-123']]], [response.json, logged]
      end

      it "reports the exception to the hook it's given" do
        reported = []
        on_error = ->(exception, env) { reported << [exception.message, env['skyward.request_id']] }
        with_env(nil) { get_failing(on_error:) }

        assert_equal [['todo 42 is secret', 'abc-123']], reported
      end

      it 'answers a 500 for middleware that raises' do
        raising = Class.new do
          def initialize(_app) = nil

          def call(_env) = raise('middleware broke')
        end
        response = with_env(nil) { get_failing { |builder| builder.use raising } }
        answered = [response.status, response.json[:request_id], lines.first[:message]]

        assert_equal [500, 'abc-123', 'middleware broke'], answered
      end

      it 'answers a 500 for a provider that raises' do
        app = Skyward.app(signatures:, logger:) do |builder|
          builder.provide :current_user, ->(_request) { raise 'sessions are down' }
          builder.mount BootFixtures::Authenticated.new
        end
        response = with_env(nil) { Skyward::API::Test.client(app).get('/me', headers: { 'X-Request-Id' => 'abc-123' }) }
        answered = [response.status, response.json[:request_id], lines.first[:message]]

        assert_equal [500, 'abc-123', 'sessions are down'], answered
      end

      it 'adds the backtrace when RACK_ENV is development' do
        assert_kind_of Array, with_env('development') { get_failing }.json[:backtrace]
      end
    end
  end

  describe 'the response helpers' do
    let(:headers) { { 'www-authenticate' => 'Bearer' } }

    def fields(value, *names) = [value.class, *names.map { |name| value.public_send(name) }, value.frozen?]

    it '.created wraps a value in a frozen Created' do
      assert_equal [Skyward::API::Responses::Created, :todo, headers, true],
                   fields(Skyward.created(:todo, headers:), :value, :headers)
    end

    it '.no_content makes a frozen NoContent' do
      made = [Skyward.no_content, Skyward.no_content(headers:)]

      assert_equal(
        [[Skyward::API::Responses::NoContent, {}, true], [Skyward::API::Responses::NoContent, headers, true]],
        made.map { |value| fields(value, :headers) }
      )
    end

    it '.bad_request, .unauthorized and .forbidden make a frozen problem with its detail and headers' do
      made = [Skyward.bad_request('Bad', headers:), Skyward.unauthorized('Sign in first'),
              Skyward.forbidden('Not yours')]

      assert_equal(
        [[Skyward::API::Responses::BadRequest, 'Bad', headers, true],
         [Skyward::API::Responses::Unauthorized, 'Sign in first', {}, true],
         [Skyward::API::Responses::Forbidden, 'Not yours', {}, true]],
        made.map { |value| fields(value, :detail, :headers) }
      )
    end

    it ".not_found makes a frozen NotFound, with no detail unless it's given" do
      made = [Skyward.not_found, Skyward.not_found('Todo 42 does not exist', headers:)]

      assert_equal(
        [[Skyward::API::Responses::NotFound, nil, {}, true],
         [Skyward::API::Responses::NotFound, 'Todo 42 does not exist', headers, true]],
        made.map { |value| fields(value, :detail, :headers) }
      )
    end

    it '.conflict and .unprocessable make a frozen problem with its detail and headers' do
      made = [Skyward.conflict('Taken', headers:), Skyward.unprocessable('Bad', headers:)]

      assert_equal(
        [[Skyward::API::Responses::Conflict, 'Taken', headers, true],
         [Skyward::API::Responses::Unprocessable, 'Bad', headers, true]],
        made.map { |value| fields(value, :detail, :headers) }
      )
    end

    describe '#redirect' do
      it "raises for a status that isn't a redirect's" do
        assert_raises_with_message(
          ArgumentError,
          "A redirect's status must be one of 301, 302, 303, 307, 308, not 200"
        ) do
          Skyward.redirect('/todos', status: 200)
        end
      end

      { 'carriage return' => ["/\rx", '"/\\rx"'], 'line feed' => ["/\nx", '"/\\nx"'] }.each do |name, (to, shown)|
        it "raises for a location with a #{name}, which would smuggle in headers of its own" do
          assert_raises_with_message(ArgumentError, "A redirect's location can't contain a line break: #{shown}") do
            Skyward.redirect(to)
          end
        end
      end

      it "makes a frozen Redirect, with a 303 unless it's given a status" do
        made = [Skyward.redirect('/todos'), Skyward.redirect('/todos/1', status: 308, headers:)]

        assert_equal(
          [[Skyward::API::Responses::Redirect, '/todos', 303, {}, true],
           [Skyward::API::Responses::Redirect, '/todos/1', 308, headers, true]],
          made.map { |value| fields(value, :to, :status, :headers) }
        )
      end
    end

    describe '#cookie' do
      def cookie(...) = Skyward.cookie(...)

      it "refuses a name that isn't a token" do
        ['', 'my session', 'a=b', 'a;b', "a\nb", 'é'].each do |name|
          message = "A cookie's name can only have letters, digits and !\#$%&'*+-.^_`|~, not #{name.inspect}"

          assert_raises_with_message(ArgumentError, message) { cookie(name, 'abc') }
        end
      end

      it 'refuses an empty domain, or one with anything but ASCII letters, digits, dots and hyphens' do
        ['', 'example.com; Path=/', "example.com\n", 'é.com'].each do |domain|
          message = "A cookie's domain can only have letters, digits, dots and hyphens, not #{domain.inspect}"

          assert_raises_with_message(ArgumentError, message) { cookie('session', 'abc', domain:) }
        end
      end

      it "refuses a path that doesn't start with /, or has a ; or anything but printable ASCII" do
        ['', 'admin', '/; Domain=example.com', "/\n", '/é'].each do |path|
          message = "A cookie's path must start with / and be printable ASCII without a ;, not #{path.inspect}"

          assert_raises_with_message(ArgumentError, message) { cookie('session', 'abc', path:) }
        end
      end

      it 'refuses a same_site other than :strict, :lax or :none' do
        assert_raises_with_message(ArgumentError, "A cookie's same_site must be :strict, :lax or :none, not :any") do
          cookie('session', 'abc', same_site: :any)
        end
      end

      it 'is Secure, HttpOnly, SameSite=Strict and for the whole host, until the browser closes' do
        assert_equal '__Host-session=abc; Path=/; Secure; HttpOnly; SameSite=Strict', cookie('__Host-session', 'abc')
      end

      it "lasts the max_age it's given" do
        assert_equal 'session=; Path=/; Max-Age=0; Secure; HttpOnly; SameSite=Strict', cookie('session', '', max_age: 0)
      end

      it "lasts until the time it's given, in GMT" do
        expires = Time.new(2027, 1, 1, 9, 30, 0, '+10:00')

        assert_equal 'session=abc; Path=/; Expires=Thu, 31 Dec 2026 23:30:00 GMT; Secure; HttpOnly; SameSite=Strict',
                     cookie('session', 'abc', expires:)
      end

      it "goes to the domain and path it's given" do
        assert_equal 'session=abc; Domain=example.com; Path=/admin; Secure; HttpOnly; SameSite=Strict',
                     cookie('session', 'abc', domain: 'example.com', path: '/admin')
      end

      it 'leaves out Secure given secure: false' do
        assert_equal 'session=abc; Path=/; HttpOnly; SameSite=Strict', cookie('session', 'abc', secure: false)
      end

      it 'leaves out HttpOnly given http_only: false' do
        assert_equal 'session=abc; Path=/; Secure; SameSite=Strict', cookie('session', 'abc', http_only: false)
      end

      it "has the same_site it's given" do
        assert_equal(
          ['session=abc; Path=/; Secure; HttpOnly; SameSite=Lax',
           'session=abc; Path=/; Secure; HttpOnly; SameSite=None'],
          %i[lax none].map { |same_site| cookie('session', 'abc', same_site:) }
        )
      end

      it 'is Partitioned given partitioned: true' do
        assert_equal 'session=abc; Path=/; Secure; HttpOnly; SameSite=Strict; Partitioned',
                     cookie('session', 'abc', partitioned: true)
      end

      it 'encodes a value so that Request#cookies reads it back' do
        value = "a b+c=/%20; Domain=example.com, \"é\"\r\n"
        pair = cookie('session', value).split('; ').first
        request = Skyward::API::Request.new({ 'skyward.request_id' => 'abc-123', 'HTTP_COOKIE' => pair })

        assert_equal({ 'session' => value }, request.cookies)
      end
    end
  end
end
