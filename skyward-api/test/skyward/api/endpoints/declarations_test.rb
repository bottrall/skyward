# frozen_string_literal: true

require 'test_helper'

describe Skyward::API::Endpoints::Declarations do
  words = Object.new.extend(Skyward::Core::Types::Words)
  let(:api) { Class.new { extend Skyward::API::Endpoints::Declarations } }

  def route(verb, path, to, **options)
    contract = { query: [], body: nil, returns: [no_content], summary: nil, description: nil }
    Skyward::API::Endpoints::Route.new(verb:, path:, to:, **contract, **options, file: nil, line: nil)
  end

  def no_content = Skyward::API::Endpoints::Answers::RESPONSES.fetch(:no_content)

  def declare(verb, path, to, on: api, **options)
    on.public_send(verb, path, returns: :no_content, **options)
    on.define_method(to) { nil }
  end

  def hook(name, only: nil) = Skyward::API::Endpoints::Hook.new(name:, only:, file: nil, line: nil)

  def hooks_unlocated(api) = api.hooks.map { |found| found.with(file: nil, line: nil) }

  def declared_unlocated(api) = api.routes.map { |found| found.with(file: nil, line: nil) }

  def refusal
    yield
    nil
  rescue ArgumentError => e
    e.message
  end

  describe '#routes' do
    it 'is empty until a route is declared' do
      assert_empty api.routes
    end
  end

  describe '#hooks' do
    it 'is empty until a hook is declared' do
      assert_empty api.hooks
    end
  end

  describe '#class_description' do
    it 'is nil until a description is declared' do
      assert_nil api.class_description
    end
  end

  describe '#description' do
    it 'refuses a second description' do
      api.description 'Things to do.'
      assert_raises_with_message(ArgumentError, "#{api} already has a description") do
        api.description 'Things to avoid.'
      end
    end

    it "sets the class's description" do
      api.description 'Things to do.'

      assert_equal 'Things to do.', api.class_description
    end

    it 'keeps a frozen copy' do
      api.description(+'Things to do.')

      assert_predicate api.class_description, :frozen?
    end
  end

  describe '#clear_declarations' do
    it "clears every declaration, so skyward serve can run a reopened class's again" do
      api.description 'Things to do.'
      api.before :require_member
      declare(:get, '/', :index)
      api.get '/:id', returns: :no_content
      api.clear_declarations

      assert_equal [[], [], [], nil], [api.routes, api.pending_routes, api.hooks, api.class_description]
    end

    it 'lets the class be described again' do
      api.description 'Things to do.'
      api.clear_declarations
      api.description 'Things to avoid.'

      assert_equal 'Things to avoid.', api.class_description
    end
  end

  describe '#before' do
    it "refuses a method name that isn't a Symbol, which a caller Steep doesn't check can pass" do
      assert_raises_with_message(
        ArgumentError,
        %(#{api} before "require_member": the method's name must be a Symbol)
      ) do
        api.before 'require_member'
      end
    end

    it "refuses an only: that isn't a Symbol, which a caller Steep doesn't check can pass" do
      assert_raises_with_message(
        ArgumentError,
        "#{api} before :require_owner: only: must be a Symbol, got [:update, :destroy]"
      ) do
        api.before :require_owner, only: %i[update destroy]
      end
    end

    it 'declares nothing when it refuses' do
      refusal { api.before 'require_member' }

      assert_empty api.hooks
    end

    it "keeps hooks in the order they're declared, each with its only:" do
      api.before :require_member
      api.before :require_owner, only: :destroy

      assert_equal [hook(:require_member), hook(:require_owner, only: :destroy)], hooks_unlocated(api)
    end

    it "records the file and line of the hook's declaration" do
      api.before :require_member
      line = __LINE__ - 1

      assert_equal({ file: __FILE__, line: }, api.hooks.first.to_h.slice(:file, :line))
    end

    it 'keeps the hooks in a frozen array' do
      api.before :require_member

      assert_predicate api.hooks, :frozen?
    end
  end

  describe '#get' do
    it 'declares a GET route on the method under it' do
      declare(:get, '/', :handle)

      assert_equal [route(:get, '/', :handle)], declared_unlocated(api)
    end
  end

  describe '#post' do
    it 'declares a POST route on the method under it' do
      declare(:post, '/', :handle)

      assert_equal [route(:post, '/', :handle)], declared_unlocated(api)
    end
  end

  describe '#put' do
    it 'declares a PUT route on the method under it' do
      declare(:put, '/', :handle)

      assert_equal [route(:put, '/', :handle)], declared_unlocated(api)
    end
  end

  describe '#patch' do
    it 'declares a PATCH route on the method under it' do
      declare(:patch, '/', :handle)

      assert_equal [route(:patch, '/', :handle)], declared_unlocated(api)
    end
  end

  describe '#delete' do
    it 'declares a DELETE route on the method under it' do
      declare(:delete, '/', :handle)

      assert_equal [route(:delete, '/', :handle)], declared_unlocated(api)
    end
  end

  describe '#created' do
    it 'is a 201 with the type' do
      assert_equal Skyward::API::Routing::Router::Created.new(type: Skyward::Core::Types.read(:string)),
                   api.created(:string)
    end
  end

  describe '#stream_events' do
    it 'is a stream of events of the type' do
      assert_equal Skyward::API::Routing::Router::Events.new(type: Skyward::Core::Types.read(:string)),
                   api.stream_events(:string)
    end
  end

  describe 'inheriting' do
    let(:parent) { api.tap { |parent| declare(:get, '/', :index, on: parent) } }

    it "starts a subclass with its parent's routes" do
      assert_equal parent.routes, Class.new(parent).routes
    end

    it "adds a subclass's routes after its parent's" do
      child = Class.new(parent)
      declare(:get, '/:id', :show, on: child)

      assert_equal [route(:get, '/', :index), route(:get, '/:id', :show)], declared_unlocated(child)
    end

    it "leaves the parent's routes alone" do
      declare(:get, '/:id', :show, on: Class.new(parent))

      assert_equal [route(:get, '/', :index)], declared_unlocated(parent)
    end

    it 'starts a cleared subclass after the routes its cleared parent declares again' do
      child = Class.new(parent)
      declare(:get, '/:id', :show, on: child)
      [parent, child].each(&:clear_declarations)
      declare(:get, '/done', :done, on: parent)
      declare(:get, '/:id', :show, on: child)

      assert_equal [route(:get, '/done', :done), route(:get, '/:id', :show)], declared_unlocated(child)
    end

    it "keeps its parent's routes with no method apart from the subclass's own" do
      parent.get '/lost', returns: :no_content
      child = Class.new(parent)
      declare(:get, '/:id', :show, on: child)

      assert_equal(
        [['/lost'], [], ['/', '/:id']],
        [child.methodless_routes, child.pending_routes, child.routes].map { |routes| routes.map(&:path) }
      )
    end

    it "runs its parent's hooks before a subclass's" do
      parent.before :require_member
      child = Class.new(parent) { before :require_owner }

      assert_equal [hook(:require_member), hook(:require_owner)], hooks_unlocated(child)
    end

    it "leaves the parent's hooks alone" do
      Class.new(parent).before :require_owner

      assert_empty parent.hooks
    end

    it 'guards a subclass with a hook its parent declares after it' do
      child = Class.new(parent) { before :require_owner }
      parent.before :require_member

      assert_equal [hook(:require_member), hook(:require_owner)], hooks_unlocated(child)
    end

    it "doesn't pass on the parent's description" do
      parent.description 'Things to do.'

      assert_nil Class.new(parent).class_description
    end

    it "starts a redefined class without the old class's routes" do
      namespace = Module.new
      namespace.const_set(:Todos, Class.new(parent))
      declare(:get, '/:id', :show, on: namespace::Todos)
      namespace.send(:remove_const, :Todos)
      namespace.const_set(:Todos, Class.new(parent))

      assert_equal [route(:get, '/', :index)], declared_unlocated(namespace::Todos)
    end
  end

  describe 'declaring' do
    let(:filters) do
      Skyward.data { field :limit, :integer, description: 'How many to return.', default: 50 }
    end

    it "refuses a query that isn't a Skyward.data class" do
      assert_raises_with_message(
        ArgumentError,
        %(#{api} GET "/": query: takes a Skyward.data class, whose fields are the query's, not :string)
      ) { api.get '/', query: :string, returns: :no_content }
    end

    it "refuses a path that isn't a String, which a caller Steep doesn't check can pass" do
      assert_raises_with_message(
        ArgumentError,
        "#{api} GET :\"/todos\": the path must be a String that starts with /"
      ) do
        api.get :'/todos', returns: :no_content
      end
    end

    it "refuses a path that doesn't start with /" do
      assert_raises_with_message(ArgumentError, %(#{api} GET "todos": the path must be a String that starts with /)) do
        api.get 'todos', returns: :no_content
      end
    end

    it "refuses a path parameter that isn't a valid keyword name" do
      assert_raises_with_message(
        ArgumentError,
        %(#{api} GET "/:2nd": path parameter "2nd" isn't a valid keyword name)
      ) do
        api.get '/:2nd', returns: :no_content
      end
    end

    it 'refuses a path parameter with no name' do
      assert_raises_with_message(ArgumentError, %(#{api} GET "/:": path parameter "" isn't a valid keyword name)) do
        api.get '/:', returns: :no_content
      end
    end

    describe 'a query field' do
      def query(type) = Skyward.data { field :near, type, description: 'Where to look.' }

      { json: :json, 'a list of lists': [[:string]] }.each do |name, type|
        it "refuses #{name} in a query" do
          written = Skyward::Core::Types.written(Skyward::Core::Types.read(type))

          assert_raises_with_message(
            ArgumentError,
            %(#{api} GET "/": a query string can't carry near, which is #{written}. ) \
            'Use a type such as :string, an enum or a list of one of them, or take it in body:'
          ) { api.get '/', query: query(type), returns: :no_content }
        end
      end

      it "refuses a mix of types when a query string can't carry one of them" do
        assert_raises_with_message(ArgumentError, /can't carry near/) do
          api.get '/', query: query(words.any_of(:string, :json)), returns: :no_content
        end
      end

      it 'takes a type that may be null, an enum, a list, or a mix of types' do
        types = [words.nullable(:date), words.enum(:here, :there), [:integer], words.any_of(:integer, :string)]

        assert_empty(types.filter_map { |type| refusal { api.get '/', query: query(type), returns: :no_content } })
      end
    end

    it 'refuses a summary with a line break' do
      assert_raises_with_message(
        ArgumentError,
        %(#{api} GET "/": summary: has a line break, but a summary is one line. Put the rest in description:)
      ) { api.get '/', returns: :no_content, summary: "List todos.\nNewest first." }
    end

    it 'refuses to route to an alias, saying to put the route above the method it names' do
      api.define_method(:index) { nil }
      api.get '/all', returns: :no_content

      assert_raises_with_message(
        ArgumentError, %(#{api} GET "/all": `all` is an alias. Put the route above `def index` instead)
      ) { api.alias_method :all, :index }
    end

    it 'declares nothing when it refuses' do
      refusal { api.get 'todos', returns: :no_content }

      assert_empty api.pending_routes
    end

    it 'waits for the method under it' do
      api.get '/', returns: :no_content

      assert_equal [[], [route(:get, '/', nil)]],
                   [api.routes, api.pending_routes.map { |found| found.with(file: nil, line: nil) }]
    end

    it 'gives every route above a method to that method, and none to the next' do
      api.put '/:id', returns: :no_content
      declare(:patch, '/:id', :update)
      api.define_method(:helper) { nil }

      assert_equal [route(:put, '/:id', :update), route(:patch, '/:id', :update)], declared_unlocated(api)
    end

    it "records the file and line of the route's declaration" do
      api.get '/', returns: :no_content
      line = __LINE__ - 1

      assert_equal({ file: __FILE__, line: }, api.pending_routes.first.to_h.slice(:file, :line))
    end

    it 'accepts a path parameter with underscores and digits' do
      declare(:get, '/:_todo_id2', :show)

      assert_equal [route(:get, '/:_todo_id2', :show)], declared_unlocated(api)
    end

    it 'keeps the whole contract' do
      declare(
        :post,
        '/',
        :create,
        query: filters,
        body: [:string],
        or: :conflict,
        summary: 'Create a todo.',
        description: 'Or several.'
      )

      assert_equal(
        [
          route(
            :post,
            '/',
            :create,
            query: filters.fields,
            body: Skyward::Core::Types.read([:string]),
            returns: [no_content, Skyward::API::Endpoints::Answers::RESPONSES.fetch(:conflict)],
            summary: 'Create a todo.',
            description: 'Or several.'
          )
        ],
        declared_unlocated(api)
      )
    end

    it 'keeps frozen copies of the strings' do
      declare(:get, +'/:id', :show, summary: +'Fetch a todo.', description: +'By its ID.')

      assert(api.routes.first.to_h.values.all?(&:frozen?))
    end

    it 'keeps the routes in a frozen array' do
      declare(:get, '/', :index)

      assert_predicate api.routes, :frozen?
    end
  end
end
