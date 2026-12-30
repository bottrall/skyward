# frozen_string_literal: true

module BootFixtures
  SIGNATURES = File.expand_path('sig', __dir__)

  def self.at(owner, snippet)
    lines = File.readlines(__FILE__)
    start = lines.index { |line| line.include?("  #{owner} = ") }.to_i
    line = start + lines.drop(start).index { |text| text.include?(snippet) }.to_i + 1
    "#{__FILE__.delete_prefix("#{Dir.pwd}/")}:#{line}"
  end

  Todo = Skyward.data do
    field :id, :integer, description: "The todo's id."
    field :title, :string, description: 'What needs doing.', example: 'Buy milk'
  end

  User = Skyward.data do
    field :id, :integer, description: "The user's id."
    field :name, :string, description: 'Their name.'
  end

  Draft = Skyward.data do
    pick Todo, :title
    field :priority, enum(:low, :high), description: 'How soon it matters.', default: :low
    field :due_on, nullable(:date), description: 'The day it should be done by.'
  end

  Filters = Skyward.data do
    field :done, nullable(:boolean), description: 'Only done, or only open, todos.'
    field :limit, :integer, description: 'How many to return.', default: 50, range: 1..200
  end

  Greeting = Skyward.data do
    field :message, :string, description: 'The greeting.'
  end

  RequestFacts = Skyward.data do
    field :authorization, nullable(:string), description: 'The authorization header.'
    field :session, nullable(:string), description: 'The session cookie.'
    field :ip, nullable(:string), description: "The client's IP."
    field :request_id, nullable(:string), description: "The request's ID."
  end

  Hello = Class.new(Skyward::API) do
    get '/:name', returns: Greeting
    def greet(name:) = Greeting.new(message: "Hello, #{name}")
  end

  Failing = Class.new(Skyward::API) do
    get '/', returns: Todo
    def fail = raise('todo 42 is secret')
  end

  Todos = Class.new(Skyward::API) do
    get '/', query: Filters, returns: [Todo], summary: 'List todos.'
    get '/done/', query: Filters, returns: [Todo]
    def index(done:, limit:) = [Todo.new(id: limit, title: done.to_s)]

    get '/:id', returns: Todo
    def show(id:) = Todo.new(id: id.to_i, title: 'Ship it')

    post '/', body: Draft, returns: Todo
    def create(body:) = Todo.new(id: 1, title: body.title)

    delete '/:id', returns: :no_content
    def destroy(id:) = (no_content if id)
  end

  NewForm = Class.new(Skyward::API) do
    get '/new', returns: Greeting
    def new_form = Greeting.new(message: 'New')
  end

  StaticFirst = Class.new(Skyward::API) do
    get '/new', returns: Greeting
    def new_form = Greeting.new(message: 'New')

    get '/:id', returns: Greeting
    def show(id:) = Greeting.new(message: id)
  end

  RootLast = Class.new(Skyward::API) do
    get '/:id', returns: Greeting
    def show(id:) = Greeting.new(message: id)

    get '/', returns: [Greeting]
    def index = []
  end

  StaticLast = Class.new(Skyward::API) do
    get '/:id', returns: Greeting
    def show(id:) = Greeting.new(message: id)

    get '/new', returns: Greeting
    def new_form = Greeting.new(message: 'New')
  end

  SameShape = Class.new(Skyward::API) do
    get '/:id', returns: Greeting
    def show(id:) = Greeting.new(message: id)

    get '/:todo_id', returns: Greeting
    def find(todo_id:) = Greeting.new(message: todo_id)
  end

  Methodless = Class.new(Skyward::API) do
    def index = []

    get '/', returns: [Greeting]
  end

  Positional = Class.new(Skyward::API) do
    get '/:id', returns: Greeting
    def show(id) = Greeting.new(message: id)
  end

  Requesting = Class.new(Skyward::API) do
    get '/', returns: RequestFacts
    def index(request:)
      RequestFacts.new(
        authorization: request.headers['authorization'],
        session: request.cookies['session'],
        ip: request.ip,
        request_id: request.request_id
      )
    end
  end

  Responding = Class.new(Skyward::API) do
    get '/:id', returns: Todo, or: :not_found
    def show(id:) = not_found("Todo #{id} does not exist")

    get '/users/:id/todo', returns: Todo
    def misfit(id:) = User.new(id: id.to_i, name: 'Ada')
  end

  Racking = Class.new(Skyward::API) do
    get '/stream', returns: :rack
    def stream
      chunks = Enumerator.new do |out|
        out << "first\n"
        out << "second\n"
      end
      [200, { 'content-type' => 'text/plain' }, chunks]
    end

    get '/letters', returns: [:string]
    def letters = %w[a b c]
  end

  RackingBody = Class.new(Skyward::API) do
    def initialize(body)
      super()
      @body = body
    end

    get '/', returns: :rack
    def text = [200, { 'content-type' => 'text/plain' }, @body]
  end

  Streaming = Class.new(Skyward::API) do
    get '/events', returns: stream_events(Todo)
    def events
      stream_events do |stream|
        stream.push(Todo.new(id: 1, title: 'Ship it'), event: 'added', id: '7')
        stream.ping
      end
    end

    get '/export', returns: :stream_bytes
    def export
      stream_bytes('text/csv', headers: { 'content-disposition' => 'attachment' }) do |stream|
        stream.write("id\n")
        stream.write("1\n")
      end
    end

    get '/failing', returns: stream_events(Todo)
    def failing
      stream_events { raise 'todo 42 is secret' }
    end
  end

  Documented = Class.new(Skyward::API) do
    description 'Things to do.'

    get '/', query: Filters, returns: [Todo], summary: 'List todos.'
    def index(done:, limit:) = [Todo.new(id: limit, title: done.to_s)]

    get '/:id', returns: Todo, or: :not_found, summary: 'Fetch a todo.', description: "It's *Markdown*."
    def show(id:) = not_found("Todo #{id} does not exist")

    post '/', body: Draft, returns: created(Todo)
    def create(body:) = created(Todo.new(id: 1, title: body.title))

    patch '/:id', body: Draft.partial, returns: Todo
    def update(id:, body:) = Todo.new(id: id.to_i, title: body.fetch(:title))

    get '/:id/elsewhere', returns: :redirect
    def moved(id:) = redirect("/#{id}")

    get '/:id/export', returns: :rack
    def export(id:) = [200, { 'content-type' => 'text/csv' }, ["#{id}\n"]]
  end

  CurrentUser = Class.new do
    def call(request)
      return Skyward.unauthorized('Sign in first') unless request.headers['authorization'] == 'Bearer ada'

      User.new(id: 1, name: 'Ada')
    end
  end

  AliasedUser = Class.new do
    def call(request) = CurrentUser.new.call(request)
  end

  Sessions = Class.new do
    def user_for(request) = CurrentUser.new.call(request)
  end

  UnsignedProvider = Class.new do
    def call(_request) = 'anyone'
  end

  Guard = Class.new do
    def call(_request) = Skyward.forbidden('Admins only')
  end

  ModuleProvider = Module.new do
    extend self

    def call(_request) = 'anyone'
  end

  ClassProvider = Class.new do
    def self.call(_request) = 'anyone'
  end

  Authenticated = Class.new(Skyward::API) do
    get '/me', returns: User
    def me(current_user:) = current_user

    get '/todos', query: Filters, returns: [Todo]
    def index(tenant:, done:, current_user:, limit:)
      [Todo.new(id: limit, title: [tenant, current_user.name, done].compact.join(' '))]
    end
  end

  Projects = Class.new(Skyward::API) do
    before :require_member
    before :require_owner, only: :destroy

    get '/', returns: [Todo]
    def index = []

    delete '/:id', returns: :no_content, or: :conflict
    def destroy(id:) = raise("Project #{id} was destroyed")

    private

    def require_member(current_user:) = (forbidden('Members only') unless current_user.name == 'Ada')

    def require_owner(request:, current_user:)
      forbidden('Owners only') unless request.headers['x-owner'] == current_user.name
    end
  end

  ArchivedProjects = Class.new(Projects) do
    get '/archived', returns: [Todo]
    def archived = []
  end

  Membership = Module.new do
    private

    def require_member(current_user:) = (forbidden('Members only') unless current_user.name == 'Ada')
  end

  Members = Class.new(Skyward::API) do
    include Membership

    before :require_member
  end

  UndefinedHook = Class.new(Skyward::API) do
    before :audit
  end

  MisspeltHook = Class.new(Skyward::API) do
    include Membership

    before :require_membr
  end

  UnroutedOnly = Class.new(Skyward::API) do
    before :audit, only: :archive

    def audit = nil

    def archive = []
  end

  MisspeltOnly = Class.new(Skyward::API) do
    before :audit, only: :destory

    delete '/', returns: :no_content
    def destroy = no_content

    def audit = nil
  end

  PositionalHook = Class.new(Skyward::API) do
    before :require_member

    def require_member(current_user) = current_user
  end

  QueryHook = Class.new(Skyward::API) do
    before :require_page

    def require_page(page: nil) = page
  end

  MisspeltProvidedHook = Class.new(Skyward::API) do
    before :require_member

    def require_member(curent_user: nil) = curent_user
  end

  MistypedUserHook = Class.new(Skyward::API) do
    before :require_member

    def require_member(current_user:) = current_user
  end

  MistypedRequestHook = Class.new(Skyward::API) do
    before :audit

    def audit(request:) = request
  end

  UntypedUserHook = Class.new(Skyward::API) do
    before :require_member

    def require_member(current_user:) = current_user
  end

  BooleanHook = Class.new(Skyward::API) do
    before :member?

    def member? = false
  end

  UnsignedHook = Class.new(Skyward::API) do
    before :require_member

    def require_member(current_user:) = current_user
  end
end
