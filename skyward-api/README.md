# Skyward API

> [!CAUTION]
> Skyward API is pre-1.0. Any release may change the API, so don't run it in production yet.

A Ruby web framework where **an endpoint is a method**, and its type signature is the API contract.

Its inputs are keyword arguments and its response is the return value. Add an RBS signature and Skyward API coerces and validates the request against it, publishes it as your OpenAPI document, and Steep checks the method against it. Leave the signature off and it's plain Ruby.

It's half of Skyward. The other half is [Skyward ORM](../skyward-orm/README.md), and you can use either without the other.

```ruby
# config.ru
require 'skyward/api'

class Hello < Skyward::API
  get '/hello/:name', to: :greet

  def greet(name:, shout: 'false')
    message = "Hello, #{name}"
    { message: shout == 'true' ? message.upcase : message }
  end
end

run(Skyward.app { |app| app.mount Hello.new })
```

```sh
$ skyward serve
$ curl localhost:9292/hello/ruby?shout=true
{"message":"HELLO, RUBY"}
```

---

## Install

```ruby
# Gemfile
gem 'skyward-api'
gem 'falcon' # for `skyward serve`
```

Skyward API supports every Ruby that isn't end-of-life (3.3 and later, as of November 2026), and runs on any Rack 3 server, such as [Falcon](https://github.com/socketry/falcon) or Puma.

---

## Endpoints

```ruby
class TodosAPI < Skyward::API
  get '/',    to: :index, summary: 'List todos, newest first.'
  get '/:id', to: :show,  summary: 'Fetch a single todo.'

  def initialize(todos:)
    super()
    @todos = todos
  end

  def index(done: nil, limit: '50')
    @todos.list(done:, limit: Integer(limit))
  end

  def show(id:)
    @todos.find(Integer(id)) || not_found
  end
end
```

Each API object is created **once**, at boot, and shared by every request.

---

## Inputs

Skyward API fills each keyword argument by its name:

| Keyword                                         | Filled from                                                                       |
| ----------------------------------------------- | --------------------------------------------------------------------------------- |
| a path parameter (`id:` for `/:id`)             | the URL path                                                                      |
| `body:`                                         | the parsed JSON request body                                                      |
| `request:`                                      | the raw `Skyward::API::Request`, for headers, cookies and the IP                  |
| a [provided](#providers) name (`current_user:`) | your provider                                                                     |
| anything else                                   | the query string                                                                  |

Without types, path and query values arrive as `String`s and `body:` arrives as a `Hash` with symbol keys, which suits pattern matching:

```ruby
post '/', to: :create

def create(body:)
  case body
  in { title: String => title } then created @todos.create(title:)
  else unprocessable 'title is required'
  end
end
```

`request:` has the request's `headers` by lowercase name (`request.headers["authorization"]`), its `cookies`, the client's `ip`, its `request_id`, and `env`, the raw Rack env.

---

## Responses

| Return                                             | Status             | Helper                    |
| -------------------------------------------------- | ------------------ | ------------------------- |
| a `Hash`, `Array`, `Data`, or anything with `to_h` | 200, JSON          | —                         |
| `Skyward::API::Responses::Created[T]`              | 201, JSON          | `created(value)`          |
| `Skyward::API::Responses::NoContent`               | 204                | `no_content`              |
| `Skyward::API::Responses::Events[T]`               | 200, event stream  | `stream_events { }`       |
| `Skyward::API::Responses::Bytes`                   | 200, as given      | `stream_bytes(type) { }`  |
| `Skyward::API::Responses::BadRequest`              | 400, problem+json  | `bad_request(detail)`     |
| `Skyward::API::Responses::Unauthorized`            | 401, problem+json  | `unauthorized(detail)`    |
| `Skyward::API::Responses::Forbidden`               | 403, problem+json  | `forbidden(detail)`       |
| `Skyward::API::Responses::NotFound`                | 404, problem+json  | `not_found(detail = nil)` |
| `Skyward::API::Responses::Conflict`                | 409, problem+json  | `conflict(detail)`        |
| `Skyward::API::Responses::Unprocessable`           | 422, problem+json  | `unprocessable(detail)`   |
| `Skyward::API::Responses::Redirect`                | 303 (or `status:`) | `redirect(to)`            |
| a Rack triple `[status, headers, body]`            | as given           | —                         |

Every response helper takes `headers:`:

```ruby
created todo, headers: { 'location' => "/todos/#{todo.id}" }
```

A header's value is a String, or an Array of Strings to send the header once for each.

Return a Rack triple for anything a value can't express, such as a file, or a status or content type of your own. A typed endpoint says so in its return type, with `rack`:

```ruby
# @rbs id: Integer
# @rbs return: rack | Responses::NotFound
def export(id:)
  todo = @todos.find(id)
  todo ? [200, { 'content-type' => 'text/csv' }, [todo.to_csv]] : not_found
end
```

### Streaming

`stream_events` keeps a response open and sends [server-sent events](https://html.spec.whatwg.org/multipage/server-sent-events.html), which a browser reads with `EventSource`. This endpoint tells every open page when a todo changes:

```ruby
# @rbs return: Responses::Events[Change]
def index
  stream_events do |stream|
    @feed.subscribe do |changes|
      until changes.closed? && changes.empty?
        change = changes.pop(timeout: 15)
        change ? stream.push(change) : stream.ping
      end
    end
  end
end
```

- `push(data)` sends one event, its `data` written as JSON by the `T` of `Responses::Events[T]`. `event:` names it, for `addEventListener`, and `id:` sets what a browser that reconnects sends back in `request.headers['last-event-id']`. For events of several types, write `Responses::Events[Added | Removed]`.
- `ping` sends a comment. It keeps a proxy from closing a quiet connection, and it's how a quiet stream finds out that the client has left. So never wait without a limit: ping every 15 seconds or so.
- **When the client leaves**, a `push` or `ping` soon after raises `Skyward::API::DisconnectedError`, usually the second one. Let it through: it runs your `ensure`s and ends the block, and nothing is logged or reported.

`@feed` gives each open stream a queue:

```ruby
class ChangeFeed
  def initialize
    @queues = []
    @mutex = Thread::Mutex.new
  end

  def subscribe
    queue = Thread::Queue.new
    @mutex.synchronize { @queues += [queue] }
    yield queue
  ensure
    @mutex.synchronize { @queues -= [queue] }
  end

  def publish(change)
    @mutex.synchronize { @queues.each { |queue| queue << change unless queue.closed? } }
  end

  def close
    @mutex.synchronize { @queues.each(&:close) }
  end
end
```

`stream_bytes(content_type)` streams anything else, a String at a time, such as an export too large to build first:

```ruby
# @rbs return: Responses::Bytes
def export
  stream_bytes('text/csv', headers: { 'content-disposition' => 'attachment; filename="todos.csv"' }) do |stream|
    @todos.each_page { |page| stream.write(page.map(&:to_csv).join) }
  end
end
```

- **If the block raises**, the client already has its 200, so the exception is logged and passed to `on_error:`, as [Errors](#errors) describes, and the response is cut short. Under Puma that looks to the client like the end, so finish a download with something it can check.
- **Falcon doesn't wait for a slow client.** It keeps what you've written in memory until the client reads it.

**Shutting down.** A server waits for open responses before it stops. End them yourself when it's told to stop, and each `EventSource` reconnects to the next process. In `config.ru`:

```ruby
%w[INT TERM].each do |signal|
  previous = trap(signal) do
    Thread.new { FEED.close }
    previous.call if previous.respond_to?(:call)
  end
end
```

Closing the feed closes each stream's queue, which ends its loop once it has sent what's left. That covers Falcon, and Puma's single mode. For Puma's cluster mode, set the handler in `config/puma.rb` too:

```ruby
trapped_in = nil
before_thread_start do
  next if trapped_in == Process.pid

  trapped_in = Process.pid
  previous = trap('TERM') do
    Thread.new { FEED.close }
    previous.call
  end
end
```

### Cookies

`cookie(name, value)` writes a `set-cookie` header's value with safe defaults, to pass in any response helper's `headers:`:

```ruby
def sign_in(body:)
  session = @sessions.start(body)
  no_content headers: { 'set-cookie' => cookie('__Host-session', session.token, max_age: 30 * 24 * 60 * 60) }
end

def sign_out
  no_content headers: { 'set-cookie' => cookie('__Host-session', '', max_age: 0) }
end
```

| Keyword        | Default   |
| -------------- | --------- |
| `max_age:`     | `nil`     |
| `expires:`     | `nil`     |
| `domain:`      | `nil`     |
| `path:`        | `'/'`     |
| `secure:`      | `true`    |
| `http_only:`   | `true`    |
| `same_site:`   | `:strict` |
| `partitioned:` | `false`   |

The value isn't signed or encrypted.

---

## Types

Write [RBS](https://github.com/ruby/rbs) signatures inline with [rbs-inline](https://github.com/soutaro/rbs-inline), or in `sig/*.rbs` files. With rbs-inline in your bundle, `skyward serve`, `skyward routes` and `skyward openapi` regenerate `sig/generated` from your inline annotations, so you never run rbs-inline yourself. The app reads `sig/` when it boots, so commit it and deploy it.

A file whose signatures name Skyward API's types starts with `# @rbs use Skyward::API::*`, so they can write `Responses::NotFound`, `Responses::Created[Todo]` and `Request`. The line reaches only signatures: Ruby code, and a `#:` after an expression, write the full name (`Skyward::API::Responses::NotFound`).

```ruby
# rbs_inline: enabled
# @rbs use Skyward::API::*

Todo = Data.define(
  :id,        #: Integer
  :title,     #: String
  :priority,  #: :low | :normal | :high
  :due_on,    #: Date?
  :done       #: bool
)

NewTodo = Data.define(
  :title,     #: String
  :priority,  #: :low | :normal | :high
  :due_on     #: Date?
)

class TodosAPI < Skyward::API
  description 'Things to do, and the satisfaction of ticking them off.'

  get    '/',             to: :index,    summary: 'List todos, newest first.'
  get    '/:id',          to: :show,     summary: 'Fetch a single todo.'
  post   '/',             to: :create,   summary: 'Create a todo.'
  post   '/:id/complete', to: :complete, summary: 'Mark a todo as done.', description: <<~TEXT
    Marking a todo that's already done is fine: it stays done, and the
    response is the same.
  TEXT
  delete '/:id',          to: :destroy,  summary: 'Delete a todo.'

  # @rbs @todos: TodoStore

  # @rbs todos: TodoStore
  # @rbs return: void
  def initialize(todos:)
    super()
    @todos = todos
  end

  # @rbs done: bool?
  # @rbs limit: Integer
  # @rbs return: Array[Todo]
  def index(done: nil, limit: 50)
    @todos.list(done:, limit:)
  end

  # @rbs id: Integer
  # @rbs return: Todo | Responses::NotFound
  def show(id:)
    @todos.find(id) || not_found
  end

  # @rbs body: NewTodo
  # @rbs return: Responses::Created[Todo]
  def create(body:)
    created @todos.create(**body.to_h)
  end

  # @rbs id: Integer
  # @rbs return: Todo | Responses::NotFound
  def complete(id:)
    @todos.complete(id) || not_found
  end

  # @rbs id: Integer
  # @rbs return: Responses::NoContent | Responses::NotFound
  def destroy(id:)
    @todos.delete(id) ? no_content : not_found
  end
end
```

A response has only the fields its type declares.

### How types map

| RBS                        | Accepts                                                           | OpenAPI                                  |
| -------------------------- | ----------------------------------------------------------------- | ---------------------------------------- |
| `String`                   | string                                                            | `string`                                 |
| `Integer`                  | `42`, or `"42"` in a path or query                                | `integer`                                |
| `Float`                    | number                                                            | `number`                                 |
| `BigDecimal`               | a decimal string, such as `"12.50"`                               | `string`, format `decimal`               |
| `bool`                     | `true` / `false`, or `"true"`, `"false"`, `"1"`, `"0"` in a query | `boolean`                                |
| `Date`, `Time`             | ISO 8601 strings                                                  | `string`, format `date` / `date-time`    |
| `T?`                       | absent or `null`                                                  | not required / nullable                  |
| `:low \| :high`            | `"low"` or `"high"`, given to you as a Symbol                     | `enum`                                   |
| `Array[T]`                 | array; repeated keys in a query (`?tag=a&tag=b`)                  | `array`                                  |
| `Hash[String, T]`          | object; an `untyped` value keeps String keys at every level       | `object` with `additionalProperties`     |
| `{ id: Integer }` (record) | object                                                            | inline `object`                          |
| a class with typed readers | object                                                            | `object` component, referenced by `$ref` |
| `A \| B` (such classes)   | either                                                            | `oneOf`                                  |

A validation failure looks like this:

```json
{
  "type": "about:blank",
  "title": "Unprocessable Content",
  "status": 422,
  "errors": [
    {
      "at": "body.priority",
      "message": "expected :low | :normal | :high, got \"urgent\""
    },
    {
      "at": "body.due_on",
      "message": "expected Date (YYYY-MM-DD), got \"next tuesday\""
    }
  ]
}
```

---

## OpenAPI docs

```ruby
Skyward.app(docs: true) do |app|
  # mount the app's APIs here
end
```

| Path            | Serves                       |
| --------------- | ---------------------------- |
| `/openapi.json` | the OpenAPI 3.1 document     |
| `/docs`         | an interactive API reference |

To generate a client, write the document to a file:

```sh
$ skyward openapi > openapi.json
```

### Documenting your API

```ruby
App = Skyward.app(
  docs: true,
  title: 'Best Todos Ever',
  version: '1.0.0',
  description: 'Lists of things to do, and the todos on them.'
) do |app|
  # mount the app's APIs here
end

class TodosAPI < Skyward::API
  description 'Things to do, and the satisfaction of ticking them off.'

  get  '/',             to: :index,    summary: 'List todos, newest first.'
  post '/:id/complete', to: :complete, summary: 'Mark a todo as done.', description: <<~TEXT
    Marking a todo that's already done is fine: it stays done, and the
    response is the same.
  TEXT

  def index(done: nil, limit: 50)
    # list the todos
  end

  def complete(id:)
    # mark the todo as done
  end
end
```

### Names in the document

- Each API class is a tag, named by its constant path with `::` as `.`, so `Admin::TodosAPI` is `Admin.TodosAPI`.
- Each operation's ID is its tag and its method, such as `Admin.TodosAPI_index`. IDs are unique, so with `docs: true`, route each method once and mount each class once.
- Each class with typed readers is a schema, named by its constant path the same way, so `Statuses::Record` is `Statuses.Record`. `Problem` is the schema of every problem+json response.

To name a schema yourself, pass `schema_names:`:

```ruby
Skyward.app(docs: true, schema_names: { Statuses::Record => 'Status' }) do |app|
  # mount the app's APIs here
end
```

### The API reference

`/docs` renders the document with [Scalar](https://github.com/scalar/scalar), loaded from the jsDelivr CDN. `scalar_url:` loads it from anywhere else, such as a copy your app serves itself:

```ruby
# public/scalar.js is dist/browser/standalone.js from the @scalar/api-reference package.
Skyward.app(docs: true, scalar_url: '/scalar.js') do |app|
  app.static '/', from: 'public'
  # ...
end
```

---

## Building an app

```ruby
# app.rb
require 'skyward/api'
require_relative 'todos_api'

App = Skyward.app(docs: true) do |app|
  todos = TodoStore.new(database: DB)

  app.use Rack::Deflater
  app.static '/', from: 'public'

  app.mount TodosAPI.new(todos:), at: '/todos'
end
```

| Option           | Default     | What it does                                                                                                                                                      |
| ---------------- | ----------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `docs:`          | `false`     | Serves the [OpenAPI docs](#openapi-docs). `title:`, `version:`, `description:`, `schema_names:` and `scalar_url:` set what's in them.                               |
| `signatures:`    | `'sig'`     | The directory your `.rbs` files are in.                                                                                                                           |
| `strict:`        | `false`     | Refuses to boot if any endpoint is untyped. `SKYWARD_STRICT=1` in the environment turns it on too.                                                                |
| `max_body_size:` | `1_048_576` | The largest request body, in bytes. A larger one gets a 413.                                                                                                      |
| `logger:`        | `$stdout`   | Where the JSON log lines go: one for each request, with its method, path, status, duration and request ID, and one for each exception. Anything with `info(String)`, or `nil` for none. |
| `on_error:`      | `nil`       | Called with each exception: see [Errors](#errors).                                                                                                                |

Every response carries an `x-request-id`: the request's own `X-Request-Id`, or a new one.

### Middleware

`use` takes a class and its arguments, or a block, whose arguments Steep checks:

```ruby
app.use Rack::Deflater
app.use { |next_app| RateLimit.new(next_app, limit: 10) }
```

### Static files

Your routes come first, then each `static` in order:

```ruby
app.static '/assets', from: 'public/assets', cache_control: { public: true, max_age: 31_536_000, immutable: true }
app.static '/', from: 'public', fallback: 'index.html'
```

`fallback:` answers a page load no route or file matches, and only requests that accept `text/html`.

---

## Providers

Register a provider, and any endpoint that asks for that keyword gets its value:

```ruby
# @rbs use Skyward::API::*

class CurrentUser
  # @rbs @sessions: Sessions

  # @rbs sessions: Sessions
  # @rbs return: void
  def initialize(sessions:)
    @sessions = sessions
  end

  # @rbs request: Request
  # @rbs return: User | Responses::Unauthorized
  def call(request)
    @sessions.user_for(request.cookies['__Host-session']) || Skyward.unauthorized('Sign in first')
  end
end

App = Skyward.app do |app|
  app.provide :current_user, CurrentUser.new(sessions: Sessions.new)
  app.mount TodosAPI.new(todos:), at: '/todos'
end
```

```ruby
get '/', to: :index

# @rbs current_user: User
# @rbs return: Array[Todo]
def index(current_user:)
  @todos.for(current_user)
end
```

- A provider is anything that responds to `call(request)`: an instance of a class, a lambda or a method.
- `Skyward.unauthorized`, `Skyward.forbidden`, `Skyward.bad_request` and `Skyward.redirect` build a response outside an API class.

---

## Hooks

A hook runs before an API class's endpoints, for all of them or for one:

```ruby
# @rbs use Skyward::API::*

class ProjectsAPI < Skyward::API
  before :require_member
  before :require_owner, only: :destroy

  get    '/',    to: :index
  delete '/:id', to: :destroy

  # Your endpoints, as usual.

  private

  # @rbs current_user: User
  # @rbs return: Responses::Forbidden?
  def require_member(current_user:)
    forbidden('Members only') unless current_user.member?
  end

  # @rbs current_user: User
  # @rbs return: Responses::Forbidden?
  def require_owner(current_user:)
    forbidden('Owners only') unless current_user.owner?
  end
end
```

- `only:` takes one endpoint. For two, declare the hook twice.
- Return a response or `nil`. Anything else is a 500.
- A hook's keywords are provided values and `request:` only.

---

## Errors

Returning a value that doesn't fit the endpoint's return type raises `Skyward::API::ReturnTypeError`.

When `RACK_ENV` (or `APP_ENV` without it) is `development`, a 500 includes the exception and its backtrace.

To send exceptions to Sentry or a similar service, pass `on_error:`, anything that responds to `call(exception, env)`:

```ruby
report = ->(exception, env) { Sentry.capture_exception(exception, tags: { request_id: env['skyward.request_id'] }) }

App = Skyward.app(on_error: report) do |app|
  app.mount TodosAPI.new(todos:), at: '/todos'
end
```

---

## Testing

Call the method:

```ruby
describe TodosAPI do
  it "answers 404 for a todo that doesn't exist" do
    api = TodosAPI.new(todos: FakeTodos.new)

    assert_instance_of Skyward::API::Responses::NotFound, api.show(id: 404)
  end
end
```

Or test the whole stack with the test client:

```ruby
describe 'POST /todos' do
  let(:client) { Skyward::API::Test.client(App) }

  it "rejects a priority that doesn't exist" do
    response = client.post '/todos', json: { title: 'Ship it', priority: 'urgent' }

    assert_equal 422, response.status
    assert_equal 'body.priority', response.json[:errors].first[:at]
  end
end
```

It also takes `headers:` and `cookies:`. It reads a [stream](#streaming) to its end, so give the test a source that ends, such as a queue it has already filled and closed.

---

## CLI

`skyward serve` runs `config.ru`, and the others load `app.rb`, which assigns `App = Skyward.app { ... }`.

| Command           | Does                                                                                       |
| ----------------- | ------------------------------------------------------------------------------------------ |
| `skyward serve`   | runs the app in development, on `PORT` (default 9292), and reloads it when a file changes  |
| `skyward routes`  | prints every route with its handler and signature                                          |
| `skyward openapi` | writes the OpenAPI document to stdout                                                      |
| `skyward check`   | checks the generated signatures are current, boots the app in strict mode and runs Steep   |

```
$ skyward routes
GET     /todos               TodosAPI#index     (?done: bool?, ?limit: Integer) -> Array[Todo]
GET     /todos/:id           TodosAPI#show      (id: Integer) -> (Todo | Responses::NotFound)
POST    /todos               TodosAPI#create    (body: NewTodo) -> Responses::Created[Todo]
POST    /todos/:id/complete  TodosAPI#complete  (id: Integer) -> (Todo | Responses::NotFound)
DELETE  /todos/:id           TodosAPI#destroy   (id: Integer) -> (Responses::NoContent | Responses::NotFound)
```

If your app has a Zeitwerk loader, call `loader.enable_reloading` on it in development, so `skyward serve` can reload it.

Run `skyward check` in CI. It needs rbs-inline and Steep in the app's bundle, and a `Steepfile`.
