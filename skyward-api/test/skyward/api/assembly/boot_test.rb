# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/boot/boot_fixtures'

describe Skyward::API::Assembly::Boot do
  define_method(:boot) do |*mounts, providers: {}|
    Skyward::API::Assembly::Boot.endpoints(
      mounts.map { |api, prefix| Skyward::API::Assembly::Builder::Mount.new(api:, at: prefix) },
      providers:,
      lookup: Skyward::Core::Signatures::Lookup.new(BootFixtures::SIGNATURES),
      max_body_size: 10
    )
  end

  def refusal(*mounts, providers: {})
    assert_raises(Skyward::Core::BootError) { boot(*mounts, providers:) }.message
  end

  def keyword(name, source, type, field: nil)
    Skyward::API::Routing::Router::Keyword.new(name:, source:, type: Skyward::Core::Types.read(type), field:)
  end

  def endpoint(endpoints, to, verb = 'GET') = endpoints.find { |found| found.to == to && found.verb == verb }

  def hooked(endpoints) = endpoints.to_h { |found| [found.to, found.hooks.map { |hook| hook.callable.name }] }

  let(:todos) { BootFixtures::Todos.new }
  let(:current_user) { BootFixtures::CurrentUser.new }

  describe '.endpoints' do
    it 'refuses a route with no method under it, with carets under its path' do
      assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::Methodless.new, '/todos'])
        BootFixtures::Methodless (GET /todos)
          It has no method. Define its method right below it.

            #{BootFixtures.at('Methodless', 'get ')}
            get '/', returns: [Greeting]
                 ^
      MESSAGE
    end

    it 'refuses a route with no method in a parent class' do
      child = Class.new(BootFixtures::Methodless)

      assert_match(%r{ \(GET /todos\)\n  It has no method\.}, refusal([child.new, '/todos']))
    end

    describe 'shadowing' do
      it 'refuses a route that a route before it in the same class matches every path of, under both paths' do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::StaticLast.new, '/'])
          BootFixtures::StaticLast#new_form (GET /new)
            BootFixtures::StaticLast#show (GET /:id) is tried first and matches every path this route does, so this route is never reached. Declare the static route first.

              #{BootFixtures.at('StaticLast', 'get ')}
              get '/:id', returns: Greeting
                   ^^^^
              ...
              get '/new', returns: Greeting
                   ^^^^
        MESSAGE
      end

      it 'refuses a route that a route in an earlier mount matches every path of' do
        assert_match(
          %r{\ABootFixtures::NewForm#new_form \(GET /todos/new\)\n  BootFixtures::Todos#show \(GET /todos/:id\) is},
          refusal([todos, '/todos'], [BootFixtures::NewForm.new, '/todos'])
        )
      end

      it 'refuses a route with the same shape as one before it' do
        assert_match(
          %r{#show \(GET /:id\) is tried first and matches exactly the same paths, so this route is never reached\.},
          refusal([BootFixtures::SameShape.new, '/'])
        )
      end

      it 'allows a static route declared before a parameter in its place' do
        assert_equal %i[new_form show], boot([BootFixtures::StaticFirst.new, '/']).map(&:to)
      end

      it 'allows the root path after a parameter, which never matches an empty segment' do
        assert_equal %i[show index], boot([BootFixtures::RootLast.new, '/']).map(&:to)
      end
    end

    it "refuses a route that doesn't fit its method, labelled with the class, method and route" do
      assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::Positional.new, '/todos'])
        BootFixtures::Positional#show (GET /todos/:id)
          The method takes positional arguments or **rest, but Skyward API passes only named keywords. Take each input as a keyword, such as `id:`.

            #{BootFixtures.at('Positional', 'def ')}
            def show(id) = Greeting.new(message: id)
                     ^^
      MESSAGE
    end

    it "refuses a parameter of the mount's path that a route's query fills too" do
      klass = Class.new(Skyward::API) do
        get '/', query: BootFixtures::Filters, returns: :no_content
        def index(done:, limit:) = (no_content if done && limit)
      end

      assert_raises_with_message(Skyward::Core::BootError, /path parameter :limit, and its query: has a field/) do
        boot([klass.new, '/top/:limit'])
      end
    end

    it 'builds an endpoint for each route, in mount order and then declaration order' do
      endpoints = boot([todos, '/todos'], [BootFixtures::NewForm.new, '/forms'])

      assert_equal %i[index index show create destroy new_form], endpoints.map(&:to)
    end

    it 'builds an endpoint for each prefix an object is mounted at' do
      form = BootFixtures::NewForm.new

      assert_equal [['', 'todos', 'new'], ['', 'tasks', 'new']], boot([form, '/todos'], [form, '/tasks']).map(&:pattern)
    end

    it "records the route's verb, the object and the method" do
      show = endpoint(boot([todos, '/todos']), :show)

      assert_equal ['GET', todos, :show], [show.verb, show.api, show.to]
    end

    it "keeps the route's label, summary and description" do
      show = endpoint(boot([BootFixtures::Documented.new, '/todos']), :show)

      assert_equal ['BootFixtures::Documented#show (GET /todos/:id)', 'Fetch a todo.', "It's *Markdown*."],
                   [show.label, show.summary, show.description]
    end

    it "joins the prefix to a route's path with one slash, as a pattern of segments and parameters" do
      assert_equal ['', 'todos', :id], endpoint(boot([todos, '/todos']), :show).pattern
    end

    it 'joins the prefix to a root route without a trailing slash' do
      assert_equal ['', 'todos'], endpoint(boot([todos, '/todos']), :index).pattern
    end

    it "drops a trailing slash from the prefix and the route's path" do
      assert_equal ['', 'todos', 'done'], boot([todos, '/todos/']).fetch(1).pattern
    end

    it 'puts a route mounted at / at its own path' do
      assert_equal ['', :id], endpoint(boot([todos, '/']), :show).pattern
    end

    it 'puts a root route mounted at / at /' do
      assert_equal ['', ''], endpoint(boot([todos, '/']), :index).pattern
    end

    it 'takes a path parameter as a String' do
      assert_equal [keyword(:id, :path, :string)], endpoint(boot([todos, '/']), :show).keywords
    end

    it 'takes a keyword from the query string for each field of query:' do
      done, limit = BootFixtures::Filters.fields

      assert_equal [keyword(:done, :query, done.type, field: done), keyword(:limit, :query, :integer, field: limit)],
                   endpoint(boot([todos, '/']), :index).keywords
    end

    it 'takes body: from the body' do
      assert_equal [keyword(:body, :body, BootFixtures::Draft)], endpoint(boot([todos, '/']), :create, 'POST').keywords
    end

    it "asks for the request only when the method takes request:, which isn't one of its keywords" do
      endpoints = boot([todos, '/todos'], [BootFixtures::Requesting.new, '/me'])
      index = endpoints.last
      passed = [endpoint(endpoints, :show), index].map do |found|
        found.inputs.call({ 'skyward.request_id' => 'a' }, { id: '1' }).value.keys
      end

      assert_equal [%i[id], %i[request], []], [*passed, index.keywords]
    end

    it "keeps an endpoint's providers in its method's order" do
      tenant = ->(request) { request.headers['x-tenant'] }
      endpoints = boot([BootFixtures::Authenticated.new, '/'], providers: { current_user:, tenant: })

      assert_equal([%i[current_user], %i[tenant current_user]], endpoints.map { |found| found.providers.map(&:name) })
    end

    it 'compiles the inputs into the endpoint, reading a body up to max_body_size' do
      create = endpoint(boot([todos, '/']), :create, 'POST')

      assert_equal :content_too_large, create.inputs.call({ 'CONTENT_LENGTH' => '11' }, {})
    end

    it "compiles a serializer for the contract, whose errors start with the route's label" do
      show = endpoint(boot([todos, '/']), :show)

      assert_raises_with_message(
        Skyward::API::ReturnTypeError,
        "BootFixtures::Todos#show (GET /:id) returned 42, which isn't BootFixtures::Todo"
      ) { show.serializer.call(42) }
    end

    describe 'hooks' do
      let(:projects) { boot([BootFixtures::Projects.new, '/'], providers: { current_user: }) }

      it 'puts a hook before every endpoint, and one with only: before the endpoint it names, in order' do
        assert_equal({ index: [:require_member], destroy: %i[require_member require_owner] }, hooked(projects))
      end

      it "puts a parent's hooks before a subclass's own endpoints" do
        endpoints = boot([BootFixtures::ArchivedProjects.new, '/'], providers: { current_user: })

        assert_equal [:require_member], hooked(endpoints).fetch(:archived)
      end

      it "leaves another mount's endpoints alone" do
        endpoints = boot(
          [BootFixtures::Projects.new, '/'],
          [BootFixtures::Hello.new, '/hello'],
          providers: { current_user: }
        )

        assert_empty hooked(endpoints).fetch(:greet)
      end

      it "compiles the hooks into the endpoint's inputs" do
        assert_equal 401, projects.first.inputs.call({ 'skyward.request_id' => 'abc-123' }, {}).first
      end
    end
  end
end
