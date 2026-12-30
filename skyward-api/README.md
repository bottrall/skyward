# Skyward API

> [!CAUTION]
> Skyward API is pre-1.0. Any release may change the API, so don't run it in production yet.

A Ruby web framework where **an endpoint is a method**, and the route above it is the API contract.

The route declares what the endpoint takes and returns. Skyward API validates each request against it, publishes it as your OpenAPI document, and Steep checks the method against it.

It's half of Skyward. The other half is [Skyward ORM](../skyward-orm/README.md), and you can use either without the other.

```ruby
# config.ru
require 'skyward/api'

class Hello < Skyward::API
  Shout = Skyward.data do
    field :shout, :boolean, description: 'Whether to shout.', default: false
  end

  get '/hello/:name', query: Shout, returns: :string, summary: 'Greet someone.'
  def greet(name:, shout:)
    message = "Hello, #{name}"
    shout ? message.upcase : message
  end
end

run(Skyward.app { |app| app.mount Hello.new })
```

```sh
$ skyward serve
$ curl localhost:9292/hello/ruby?shout=true
"HELLO, RUBY"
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
  description 'Things to do, and the satisfaction of ticking them off.'

  Todo = Skyward.data do
    field :id, :integer, description: "The todo's id."
    field :title, :string, description: 'What needs doing.', length: 1..200, example: 'Buy milk'
    field :priority, enum(:low, :normal, :high), description: 'How soon it matters.', default: :normal
    field :due_on, nullable(:date), description: 'The day it should be done by.'
    field :done, :boolean, description: "Whether it's been ticked off."
  end

  NewTodo = Skyward.data do
    pick Todo, :title, :priority, :due_on
  end

  Filters = Skyward.data do
    field :done, nullable(:boolean), description: 'Only done, or only open, todos.'
    field :limit, :integer, description: 'How many to return.', default: 50, range: 1..200
  end

  def initialize(todos:)
    super()
    @todos = todos
  end

  get '/', query: Filters, returns: [Todo], summary: 'List todos, newest first.'
  def index(done:, limit:) = @todos.list(done:, limit:)

  get '/:id', returns: Todo, or: :not_found, summary: 'Fetch a single todo.'
  def show(id:) = @todos.find(id.to_i) || not_found

  post '/', body: NewTodo, returns: created(Todo), summary: 'Create a todo.'
  def create(body:) = created @todos.create(**body.to_h)

  patch '/:id', body: NewTodo.partial, returns: Todo, or: :not_found, summary: 'Change a todo.'
  def update(id:, body:) = @todos.update(id.to_i, **body) || not_found

  delete '/:id', returns: :no_content, or: :not_found, summary: 'Delete a todo.'
  def destroy(id:) = @todos.delete(id.to_i) ? no_content : not_found
end
```

`get`, `post`, `put`, `patch` and `delete` each route to the method below them:

| Option         | Declares                                                                            |
| -------------- | ----------------------------------------------------------------------------------- |
| `query:`       | the query string's fields, as a [data class](#data-classes)                         |
| `body:`        | the [type](#types) of the JSON request body                                         |
| `returns:`     | the type of the response, or [another response](#responses). It's required          |
| `or:`          | the other responses the method may return: one, or a list                           |
| `summary:`     | one line for the docs                                                               |
| `description:` | the rest, in Markdown                                                               |

Each API object is created **once**, at boot, and shared by every request.

---

## Inputs

An endpoint's keywords are its inputs:

| Keyword                                         | Gets                                                                              |
| ----------------------------------------------- | --------------------------------------------------------------------------------- |
| a path parameter (`id:` for `/:id`)             | the String in the URL, for you to convert                                         |
| a field of `query:`                             | its value from the query string                                                   |
| `body:`                                         | the request body: an instance of the class, or a Hash when it's `.partial`        |
| `request:`                                      | the raw `Skyward::API::Request`, for headers, cookies and the IP                  |
| a [provided](#providers) name (`current_user:`) | your provider's value                                                             |

`request:` has the request's `headers` by lowercase name (`request.headers["authorization"]`), its `cookies`, the client's `ip`, its `request_id`, and `env`, the raw Rack env.

A request that doesn't fit gets a 422, and never reaches your method:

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

## Data classes

`Skyward.data` defines a Ruby `Data` class from its fields:

```ruby
Address = Skyward.data do
  field :street, :string, description: 'The street and number.', length: 1..100
  field :country, :string, description: 'The two-letter country code.', length: 2..2, example: 'AU'
end
```

| Option         | What it does                                                                                    |
| -------------- | ----------------------------------------------------------------------------------------------- |
| `description:` | Says what the field is, in the docs.                                                            |
| `default:`     | Its value when it's left out.                                                                   |
| `length:`      | Limits a string's characters, `:bytes`' bytes or a list's items, such as `1..200` or `..10`.    |
| `range:`       | Limits a number.                                                                                |
| `example:`     | An example for the docs.                                                                        |

- `pick Todo, :title, :due_on` takes fields from another data class, or from a [Skyward ORM](../skyward-orm/README.md) table class, with everything they declare.
- A field can be left out if it has a default or is `nullable`, which makes it `nil`. Every other field is required.
- `NewTodo.partial`, for a `PATCH`, makes every field optional and ignores the defaults. The body is a Hash of only the fields that were sent, so a `null` differs from a field left out.
- A response has only the fields its class declares.

---

## Types

| Type                        | In Ruby                     | In JSON                                                        | OpenAPI                                       |
| --------------------------- | --------------------------- | -------------------------------------------------------------- | --------------------------------------------- |
| `:string`                   | `String`                    | string                                                         | `string`                                      |
| `:integer`                  | `Integer`                   | integer                                                        | `integer`                                     |
| `:int32`, `:int16`          | `Integer`                   | integer in its range                                           | `integer`, format `int32` / `int16`           |
| `:float`                    | `Float`                     | number                                                         | `number`                                      |
| `:decimal`                  | `BigDecimal`                | a decimal string, such as `"12.50"`                            | `string`, format `decimal`                    |
| `:boolean`                  | `true` or `false`           | `true` / `false`, and also `1` / `0` in a query                | `boolean`                                     |
| `:date`, `:time`            | `Date`, `Time`              | ISO 8601 strings                                               | `string`, format `date` / `date-time`         |
| `:uuid`                     | `String`                    | a UUID                                                         | `string`, format `uuid`                       |
| `:bytes`                    | binary `String`             | base64                                                         | `string`, base64                              |
| `enum(:low, :high)`         | a Symbol, or a String for `enum('low', 'high')` | `"low"` or `"high"`                        | `string`, with `enum`                         |
| `enum(12, 24)`              | an `Integer`                | `12` or `24`                                                   | `integer`, with `enum`                        |
| `nullable(:date)`           | the value or `nil`          | the value or `null`                                            | nullable                                      |
| `[:string]`                 | `Array`                     | array; repeated keys in a query (`?tag=a&tag=b`)               | `array`                                       |
| a data or table class       | an instance                 | object                                                         | `object` component, referenced by `$ref`      |
| `any_of(Card, BankAccount)` | whichever it fits           | any of them                                                    | `anyOf`                                       |
| `:json`                     | `Hash` with String keys     | any object                                                     | `object`                                      |
| `:untyped`                  | anything                    | anything                                                       | anything                                      |

---

## Responses

| `returns:` or `or:`     | Return                             | Status                                    |
| ----------------------- | ---------------------------------- | ----------------------------------------- |
| a [type](#types)        | a value of that type               | 200, JSON                                 |
| `created(Todo)`         | `created(value)`                   | 201, JSON                                 |
| `:no_content`           | `no_content`                       | 204                                       |
| `stream_events(Change)` | `stream_events { }`                | 200, event stream                         |
| `:stream_bytes`         | `stream_bytes(type) { }`           | 200, as given                             |
| `:bad_request`          | `bad_request(detail)`              | 400, problem+json                         |
| `:unauthorized`         | `unauthorized(detail)`             | 401, problem+json                         |
| `:forbidden`            | `forbidden(detail)`                | 403, problem+json                         |
| `:not_found`            | `not_found(detail = nil)`          | 404, problem+json                         |
| `:conflict`             | `conflict(detail)`                 | 409, problem+json                         |
| `:unprocessable`        | `unprocessable(detail)`            | 422, problem+json                         |
| `:redirect`             | `redirect(to)`                     | 303 (or `status:`)                        |
| `:rack`                 | a triple `[status, headers, body]` | as given                                  |

Each helper returns an instance of a class in `Skyward::API::Responses`, such as `Skyward::API::Responses::NotFound`.

Every response helper takes `headers:`:

```ruby
created todo, headers: { 'location' => "/todos/#{todo.id}" }
```

A header's value is a String, or an Array of Strings to send the header once for each.

Return a Rack triple for anything a value can't express, such as a file, or a status or content type of your own:

```ruby
get '/:id/export', returns: :rack, or: :not_found, summary: 'Download a todo.'
def export(id:)
  todo = @todos.find(id.to_i)
  todo ? [200, { 'content-type' => 'text/csv' }, [todo.to_csv]] : not_found
end
```

### Streaming

`stream_events` keeps a response open and sends [server-sent events](https://html.spec.whatwg.org/multipage/server-sent-events.html), which a browser reads with `EventSource`. This endpoint tells every open page when a todo changes:

```ruby
get '/changes', returns: stream_events(Change), summary: 'Follow changes to todos.'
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

- `push(data)` sends one event, its `data` written as JSON. `event:` names it, for `addEventListener`, and `id:` sets what a browser that reconnects sends back in `request.headers['last-event-id']`. For events of several types, declare `stream_events(any_of(Added, Removed))`.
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
get '/export', returns: :stream_bytes, summary: 'Download every todo.'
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
post '/', body: Credentials, returns: :no_content, summary: 'Sign in.'
def sign_in(body:)
  session = @sessions.start(body)
  no_content headers: { 'set-cookie' => cookie('__Host-session', session.token, max_age: 30 * 24 * 60 * 60) }
end

delete '/', returns: :no_content, summary: 'Sign out.'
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
```

The rest comes from your code: each API class's `description`, each route's `summary:` and `description:`, and each field's `description:`, `example:`, default and limits.

### Names in the document

- Each API class is a tag, named by its constant path with `::` as `.`, so `Admin::TodosAPI` is `Admin.TodosAPI`.
- Each operation's ID is its tag and its method, such as `Admin.TodosAPI_index`. IDs are unique, so with `docs: true`, route each method once and mount each class once.
- Each data class or table class is a schema, named by its constant path the same way, so `Statuses::Record` is `Statuses.Record`. `Problem` is the schema of every problem+json response.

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
| `signatures:`    | `'sig'`     | The directory your signatures are in.                                                                                                                             |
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
# rbs_inline: enabled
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
get '/', returns: [Todo], summary: 'List your todos.'
def index(current_user:) = @todos.for(current_user)
```

- A provider is anything that responds to `call(request)`: an instance of a class, or a method.
- The keyword's type is the return type of the provider's `call`, without its responses. Write it in [RBS](https://github.com/ruby/rbs), as [rbs-inline](https://github.com/soutaro/rbs-inline) comments or in `sig/`.
- `Skyward.unauthorized`, `Skyward.forbidden`, `Skyward.bad_request` and `Skyward.redirect` build a response outside an API class.

---

## Hooks

A hook runs before an API class's endpoints, for all of them or for one:

```ruby
# rbs_inline: enabled
# @rbs use Skyward::API::*

class ProjectsAPI < Skyward::API
  before :require_member
  before :require_owner, only: :destroy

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

Returning a value the route doesn't declare raises `Skyward::API::ReturnTypeError`.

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

    assert_instance_of Skyward::API::Responses::NotFound, api.show(id: '404')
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

## Type checking

Skyward writes RBS signatures for your endpoints and data classes to `sig/generated`, so [Steep](https://github.com/soutaro/steep) can check your code. Add `rbs-inline` and `steep` to your bundle, and a `Steepfile`.

`skyward serve` keeps the signatures current as you work, and `skyward signatures` writes them once. Commit them, and deploy them if you have [providers](#providers) or hooks: the app reads their types when it boots.

Type everything else, such as your services, with rbs-inline comments, in a file that starts with `# rbs_inline: enabled`, or in `sig/`. A file whose comments name Skyward API's types also starts with `# @rbs use Skyward::API::*`, so they can write `Responses::NotFound` and `Request`.

Run `skyward check` in CI.

---

## CLI

`skyward serve` runs `config.ru`, and the others load `app.rb`, which assigns `App = Skyward.app { ... }`.

| Command              | Does                                                                                       |
| -------------------- | ------------------------------------------------------------------------------------------ |
| `skyward serve`      | runs the app in development, on `PORT` (default 9292), and reloads it when a file changes  |
| `skyward routes`     | prints every route with its handler and signature                                          |
| `skyward openapi`    | writes the OpenAPI document to stdout                                                      |
| `skyward signatures` | writes `sig/generated`                                                                     |
| `skyward check`      | boots the app, checks `sig/generated` is current and runs Steep                            |

```
$ skyward routes
GET     /todos      TodosAPI#index    (done: bool?, limit: Integer) -> Array[TodosAPI::Todo]
GET     /todos/:id  TodosAPI#show     (id: String) -> (TodosAPI::Todo | Responses::NotFound)
POST    /todos      TodosAPI#create   (body: TodosAPI::NewTodo) -> Responses::Created[TodosAPI::Todo]
PATCH   /todos/:id  TodosAPI#update   (id: String, body: TodosAPI::NewTodo::partial) -> (TodosAPI::Todo | Responses::NotFound)
DELETE  /todos/:id  TodosAPI#destroy  (id: String) -> (Responses::NoContent | Responses::NotFound)
```

If your app has a Zeitwerk loader, call `loader.enable_reloading` on it in development, so `skyward serve` can reload it.
