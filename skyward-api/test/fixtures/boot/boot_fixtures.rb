# frozen_string_literal: true

module BootFixtures
  Todo = Data.define(:id, :title)
  User = Data.define(:id, :name, :password_hash)
  Draft = Data.define(:title, :priority, :due_on)
  Holder = Class.new
  Listing = Class.new
  Node = Class.new

  Hello = Class.new(Skyward::API) do
    get '/:name', to: :greet

    def greet(name:) = { message: "Hello, #{name}" }
  end

  Failing = Class.new(Skyward::API) do
    get '/', to: :fail

    def fail = raise('todo 42 is secret')
  end

  Todos = Class.new(Skyward::API) do
    get '/', to: :index, summary: 'List todos.'
    get '/done/', to: :index
    get '/:id', to: :show
    post '/', to: :create
    delete '/:id', to: :destroy

    def index(done: nil, tags: []) = { done:, tags: }

    def show(id:) = Todo.new(id:, title: 'Ship it')

    def create(body:) = Todo.new(id: 1, title: body[:title])

    def destroy(id:) = { id: }
  end

  NewForm = Class.new(Skyward::API) do
    get '/new', to: :new_form

    def new_form = {}
  end

  StaticFirst = Class.new(Skyward::API) do
    get '/new', to: :new_form
    get '/:id', to: :show

    def new_form = {}

    def show(id:) = { id: }
  end

  RootLast = Class.new(Skyward::API) do
    get '/:id', to: :show
    get '/', to: :index

    def show(id:) = { id: }

    def index = []
  end

  StaticLast = Class.new(Skyward::API) do
    get '/:id', to: :show
    get '/new', to: :new_form

    def show(id:) = { id: }

    def new_form = {}
  end

  SameShape = Class.new(Skyward::API) do
    get '/:id', to: :show
    get '/:todo_id', to: :find

    def show(id:) = { id: }

    def find(todo_id:) = { todo_id: }
  end

  Summarised = Class.new(Skyward::API) do
    get '/', to: :index, summary: "List todos.\nNewest first."

    def index = []
  end

  Unrouted = Class.new(Skyward::API) do
    get '/', to: :index
  end

  Misrouted = Class.new(Skyward::API) do
    get '/', to: :indx

    def index = []
  end

  Private = Class.new(Skyward::API) do
    get '/', to: :index

    def index = []
    private :index
  end

  Protected = Class.new(Skyward::API) do
    get '/', to: :index

    def index = []
    protected :index
  end

  Unsigned = Class.new(Skyward::API) do
    get '/:name', to: :greet

    def greet(name:, shout: 'false', request: nil) = { name:, shout:, request: }
  end

  UnsignedMethod = Class.new(Skyward::API) do
    get '/', to: :index

    def index = []
  end

  UnsignedPositional = Class.new(Skyward::API) do
    get '/:id', to: :show

    def show(id) = { id: }
  end

  Inlined = Class.new(Skyward::API) do
    get '/:name', to: :greet

    def greet(name:, shout: 'false', request: nil) = { name:, shout:, request: }
  end

  UntypedKeyword = Class.new(Skyward::API) do
    get '/:id', to: :show

    def show(id:) = Todo.new(id: 1, title: id)
  end

  NullableUntypedKeyword = Class.new(Skyward::API) do
    get '/', to: :index

    def index(limit: nil) = Todo.new(id: 1, title: limit.to_s)
  end

  NestedUntyped = Class.new(Skyward::API) do
    get '/', to: :index

    def index(tags: []) = tags
  end

  Positional = Class.new(Skyward::API) do
    get '/:id', to: :show

    def show(id) = { id: }
  end

  KeywordRest = Class.new(Skyward::API) do
    get '/', to: :index

    def index(**filters) = filters
  end

  Renamed = Class.new(Skyward::API) do
    get '/', to: :index

    def index(limit:) = { limit: }
  end

  MadeOptional = Class.new(Skyward::API) do
    get '/', to: :index

    def index(limit: 50) = { limit: }
  end

  SignedPositionally = Class.new(Skyward::API) do
    get '/:id', to: :show

    def show(id:) = { id: }
  end

  SignedUntyped = Class.new(Skyward::API) do
    get '/:id', to: :show

    def show(id:) = { id: }
  end

  Unnamed = Class.new(Skyward::API) do
    get '/:id', to: :show

    def show(todo_id:) = { todo_id: }
  end

  Renested = Class.new(Skyward::API) do
    get '/:todo_id', to: :show

    def show(id:) = { id: }
  end

  Misspelt = Class.new(Skyward::API) do
    get '/:todo_id', to: :show

    def show(todo_idd:) = { todo_idd: }
  end

  Nested = Class.new(Skyward::API) do
    get '/:list_id/:id', to: :show

    def show(list_id:, user_id:, todo_id:) = { list_id:, user_id:, todo_id: }
  end

  Ambiguous = Class.new(Skyward::API) do
    get '/:id', to: :show

    def show(todo_id:, list_id:) = { todo_id:, list_id: }
  end

  Unmatched = Class.new(Skyward::API) do
    get '/:id', to: :show

    def show(limit: 10) = { limit: }
  end

  Wrapped = Class.new(Skyward::API) do
    get '/:id', to: :show

    def show(
      limit: 10,
      todo_id: nil
    )
      { limit:, todo_id: }
    end
  end

  Opened = Class.new(Skyward::API) do
    get '/:id', to: :show

    def show(
      todo_id: nil,
      limit: 10
    )
      { todo_id:, limit: }
    end
  end

  Aliased = Class.new(Skyward::API) do
    get '/:id', to: :find

    def show(todo_id:) = { todo_id: }
    alias_method :find, :show
  end

  MisspeltSignature = Class.new(Skyward::API) do
    get '/:id', to: :show

    def show(id:) = { id: }
  end

  TupleQuery = Class.new(Skyward::API) do
    get '/', to: :index

    def index(range:) = { range: }
  end

  MisspeltBody = Class.new(Skyward::API) do
    post '/', to: :create

    def create(body:) = body
  end

  HashBody = Class.new(Skyward::API) do
    post '/', to: :create

    def create(body:) = body
  end

  ArrayPath = Class.new(Skyward::API) do
    get '/:ids', to: :show

    def show(ids:) = { ids: }
  end

  ClassPath = Class.new(Skyward::API) do
    get '/:todo', to: :show

    def show(todo:) = { todo: }
  end

  HashPath = Class.new(Skyward::API) do
    get '/:scores', to: :show

    def show(scores:) = { scores: }
  end

  RecordQuery = Class.new(Skyward::API) do
    get '/', to: :index

    def index(filter:) = { filter: }
  end

  HashQuery = Class.new(Skyward::API) do
    get '/', to: :index

    def index(scores: nil) = { scores: }
  end

  NullableClassQuery = Class.new(Skyward::API) do
    get '/', to: :index

    def index(like: nil) = { like: }
  end

  UnionQuery = Class.new(Skyward::API) do
    get '/', to: :index

    def index(near:) = { near: }
  end

  NestedArrayQuery = Class.new(Skyward::API) do
    get '/', to: :index

    def index(grid:) = { grid: }
  end

  Requesting = Class.new(Skyward::API) do
    get '/', to: :index
    get '/:id', to: :show

    def index(request:)
      {
        authorization: request.headers['authorization'],
        session: request.cookies['session'],
        ip: request.ip,
        request_id: request.request_id
      }
    end

    def show(id:, request: nil) = Todo.new(id:, title: request.request_id)
  end

  MistypedRequest = Class.new(Skyward::API) do
    get '/', to: :index

    def index(request:) = { request: }
  end

  HashReturn = Class.new(Skyward::API) do
    get '/', to: :index

    def index = {}
  end

  DefinedTupleQuery = Class.new(Skyward::API) do
    get '/', to: :index

    define_method(:index) { |range:| { range: } }
  end

  DefinedHashReturn = Class.new(Skyward::API) do
    get '/', to: :index

    define_method(:index) { {} }
  end

  TypeAliased = Class.new(Skyward::API) do
    get '/either', to: :either
    get '/maybe', to: :maybe

    def either = 1

    def maybe = nil
  end

  Blocking = Class.new(Skyward::API) do
    get '/', to: :index

    def index(&) = []
  end

  SelfReferring = Class.new(Skyward::API) do
    get '/', to: :index

    def index = {}
  end

  Responding = Class.new(Skyward::API) do
    get '/:id', to: :show
    get '/users/:id', to: :user
    get '/users/:id/todo', to: :misfit
    post '/', to: :create
    delete '/:id', to: :destroy

    def show(id:) = not_found("Todo #{id} does not exist")

    def user(id:) = User.new(id:, name: 'Ada', password_hash: '$2a$12$secret')

    def misfit(id:) = user(id:)

    def create(body:) = created(Todo.new(id: 1, **body), headers: { 'location' => '/1' })

    def destroy(id:) = conflict("Todo #{id} is in use")
  end

  Racking = Class.new(Skyward::API) do
    get '/stream', to: :stream
    get '/letters', to: :letters
    get '/written', to: :written
    get '/single_valued', to: :single_valued
    get '/:id', to: :download

    def stream
      chunks = Enumerator.new do |out|
        out << "first\n"
        out << "second\n"
      end
      [200, { 'content-type' => 'text/plain' }, chunks]
    end

    def letters = %w[a b c]

    def written = [204, {}, []]

    def single_valued = [204, {}, []]

    def download(id:) = not_found("Todo #{id} does not exist")
  end

  Streaming = Class.new(Skyward::API) do
    get '/events', to: :events
    get '/export', to: :export
    get '/failing', to: :failing

    def events
      stream_events do |stream|
        stream.push(Todo.new(id: 1, title: 'Ship it'), event: 'added', id: '7')
        stream.ping
      end
    end

    def export
      stream_bytes('text/csv', headers: { 'content-disposition' => 'attachment' }) do |stream|
        stream.write("id\n")
        stream.write("1\n")
      end
    end

    def failing
      stream_events { raise 'todo 42 is secret' }
    end
  end

  UnsignedRacking = Class.new(Skyward::API) do
    get '/', to: :text

    def initialize(body)
      super()
      @body = body
    end

    def text = [200, { 'content-type' => 'text/plain' }, @body]
  end

  Documented = Class.new(Skyward::API) do
    description 'Things to do.'

    get '/', to: :index, summary: 'List todos.'
    get '/:id', to: :show, summary: 'Fetch a todo.', description: "It's *Markdown*."
    post '/', to: :create
    delete '/:id', to: :destroy
    get '/:id/elsewhere', to: :moved
    get '/:id/export', to: :export

    def index(done: nil, tags: [], since: nil) = [{ done:, tags:, since: }]

    def show(id:) = not_found("Todo #{id} does not exist")

    def create(body:) = created(body)

    def destroy(id:) = not_found("Todo #{id} does not exist")

    def moved(id:) = redirect("/#{id}")

    def export(id:) = [200, { 'content-type' => 'text/csv' }, ["#{id}\n"]]
  end

  CreatedHash = Class.new(Skyward::API) do
    post '/', to: :create

    def create = created({})
  end

  EventsBare = Class.new(Skyward::API) do
    get '/', to: :index

    def index = stream_events { |stream| stream.push({}) }
  end

  CreatedBare = Class.new(Skyward::API) do
    post '/', to: :create

    def create = created({})
  end

  CurrentUser = Class.new do
    def call(request)
      return Skyward.unauthorized('Sign in first') unless request.headers['authorization'] == 'Bearer ada'

      User.new(id: 1, name: 'Ada', password_hash: '$2a$12$secret')
    end
  end

  Sessions = Class.new do
    def user_for(request) = CurrentUser.new.call(request)
  end

  Visitor = Class.new do
    def call(_request) = nil
  end

  Guard = Class.new do
    def call(_request) = Skyward.forbidden('Admins only')
  end

  UnsignedProvider = Class.new do
    def call(_request) = 'anyone'
  end

  ModuleProvider = Module.new do
    extend self

    def call(_request) = 'anyone'
  end

  ClassProvider = Class.new do
    def self.call(_request) = 'anyone'
  end

  Authenticated = Class.new(Skyward::API) do
    get '/me', to: :me
    get '/todos', to: :index

    def me(current_user:) = current_user

    def index(tenant:, current_user:, limit: 50) = [Todo.new(id: limit, title: "#{tenant} #{current_user.name}")]
  end

  Visiting = Class.new(Skyward::API) do
    get '/', to: :index

    def index(visitor:) = visitor ? [visitor] : []
  end

  MistypedUser = Class.new(Skyward::API) do
    get '/', to: :index

    def index(current_user:) = [current_user]
  end

  Guarded = Class.new(Skyward::API) do
    get '/', to: :index

    def index(admin:) = [admin]
  end

  ProvidedPath = Class.new(Skyward::API) do
    get '/:current_user', to: :show

    def show(current_user:) = Todo.new(id: 1, title: current_user)
  end

  UnsignedProvided = Class.new(Skyward::API) do
    get '/', to: :index

    def index(current_user:, limit: 50) = [Todo.new(id: limit, title: current_user.name)]
  end

  UntypedProvided = Class.new(Skyward::API) do
    get '/', to: :index

    def index(current_user:, visitor:) = [Todo.new(id: current_user.id, title: visitor.to_s)]
  end

  Projects = Class.new(Skyward::API) do
    before :require_member
    before :require_owner, only: :destroy

    get '/', to: :index
    delete '/:id', to: :destroy

    def index = []

    def destroy(id:) = raise("Project #{id} was destroyed")

    private

    def require_member(current_user:) = (forbidden('Members only') unless current_user.name == 'Ada')

    def require_owner(request:, current_user:)
      forbidden('Owners only') unless request.headers['x-owner'] == current_user.name
    end
  end

  ArchivedProjects = Class.new(Projects) do
    get '/archived', to: :archived

    def archived = []
  end

  Membership = Module.new do
    private

    def require_member(current_user:) = (forbidden('Members only') unless current_user.name == 'Ada')
  end

  Members = Class.new(Skyward::API) do
    include Membership

    before :require_member

    get '/', to: :index

    def index = []
  end

  UndefinedHook = Class.new(Skyward::API) do
    before :audit

    get '/', to: :index

    def index = []
  end

  MisspeltHook = Class.new(Skyward::API) do
    include Membership

    before :require_membr
  end

  UnroutedOnly = Class.new(Skyward::API) do
    before :audit, only: :archive

    get '/', to: :index

    def index = []

    def audit = nil

    def archive = []
  end

  MisspeltOnly = Class.new(Skyward::API) do
    before :audit, only: :destory

    delete '/', to: :destroy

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

  BooleanHook = Class.new(Skyward::API) do
    before :member?

    def member? = false
  end

  MisspeltSignatureHook = Class.new(Skyward::API) do
    before :require_member

    def require_member = nil
  end

  UnsignedHook = Class.new(Skyward::API) do
    before :require_member

    get '/', to: :index

    def index = []

    def require_member(current_user:) = current_user
  end
end
