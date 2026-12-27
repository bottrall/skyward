# Skyward API

> [!CAUTION]
> Skyward API is pre-1.0. This README is its spec, most of it is built, and [Status](#status) lists exactly what is. Any release may change the API, so don't run it in production yet.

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

The rest of this README is reference. If you only read one section, read [Types](#types).

---

## Contents

- [Install](#install)
- [Endpoints](#endpoints)
- [Inputs](#inputs)
- [Responses](#responses)
- [Types](#types)
- [OpenAPI docs](#openapi-docs)
- [Building an app](#building-an-app)
- [Providers](#providers)
- [Hooks](#hooks)
- [Errors](#errors)
- [Testing](#testing)
- [Production](#production)
- [CLI](#cli)
- [Coming from other frameworks](#coming-from-other-frameworks)
- [Design principles](#design-principles)
- [Status](#status)

---

## Install

```ruby
# Gemfile
gem 'skyward-api'
```

Skyward API supports every Ruby that isn't end-of-life (3.3 and later, as of November 2026), and runs on any Rack 3 server. It recommends [Falcon](https://github.com/socketry/falcon) or Puma. `skyward serve` runs Falcon, so add `gem "falcon"` to use it.

---

## Endpoints

An endpoint is a public method. The class lists its routes at the top, and each route names the method it calls.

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

- `Skyward::API` gives the class `get`, `post`, `put`, `patch` and `delete`, and gives its instances the response helpers below. It has no initializer or state of its own, so the initializer is yours, and so are the instance variables.
- Routes go at the top of the class, so it opens with a table of everything it serves. Each names its method with `to:`, and two routes can name the same one, except in an app that serves [docs](#names-in-the-document). Below the routes, an endpoint is an ordinary method, written and typed like any other.
- A route that names a method the class doesn't have, or a path parameter the method doesn't take, fails at boot.
- An API class doesn't know where it lives. You choose the prefix when you mount it (`at: "/todos"`).
- Each API object is created **once**, at boot, and shared by every request. Per-request data arrives as arguments, never as instance state, so your handlers are thread- and fiber-safe by default.
- A route's `summary:` is its documentation, in the [OpenAPI docs](#openapi-docs). It's optional, and it's a plain Ruby string: Skyward API never reads comments.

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

Ruby already has syntax for required and optional, so Skyward API uses it. A keyword with no default is required: if it's missing, the request fails with a 422 before your method runs. A keyword with a default is optional.

Without types, path and query values arrive as `String`s and `body:` arrives as a `Hash` with symbol keys. That makes it a good fit for pattern matching:

```ruby
post '/', to: :create

def create(body:)
  case body
  in { title: String => title } then created @todos.create(title:)
  else unprocessable 'title is required'
  end
end
```

`request:` covers what typed inputs don't. It's a frozen `Skyward::API::Request`, built only for an endpoint that asks for it, or that has a provider or a hook, with the request's `headers` by lowercase name (`request.headers["authorization"]`), its `cookies`, the client's `ip`, its `request_id`, and `env`, the raw Rack env, for anything else. Its type is `Skyward::API::Request`, it never comes from the query string, and it never appears in the docs.

---

## Responses

Return a value and Skyward API turns it into a response. There's no `render`, no `halt`, and nothing is raised for an ordinary 404.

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

Error responses use [RFC 9457](https://www.rfc-editor.org/rfc/rfc9457) `application/problem+json`:

```json
{
  "type": "about:blank",
  "title": "Not Found",
  "status": 404,
  "detail": "Todo 42 does not exist"
}
```

Return a Rack triple for anything a value can't express, such as a file, or a status or content type of your own. Its status, headers and body are sent as given, so a body that streams through `each` or `call` works, though [`stream_bytes`](#streaming) also handles a client that leaves and a block that raises. Rack 3 wants lowercase header names, and Skyward API doesn't rewrite them. A typed endpoint sends a triple only when its return type says so, with `Skyward::API::rack`, which is `[Integer, Hash[String, String | Array[String]], untyped]`, written `rack` under the [`# @rbs use` line](#types):

```ruby
# @rbs id: Integer
# @rbs return: rack | Responses::NotFound
def export(id:)
  todo = @todos.find(id)
  todo ? [200, { 'content-type' => 'text/csv' }, [todo.to_csv]] : not_found
end
```

Nothing checks what a triple sends, which is why it's opt-in through the return type. An `Array[T]` return is always JSON, even with three items.

Where the return type is `untyped`, as an untyped endpoint's is, or has an `untyped` member, as `Todo | untyped` does, nothing says a value is a triple. So it's sent as one only when it's an `Array` of exactly three items: an `Integer` from 100 to 599, a `Hash`, and a body that responds to `each` or `call`. Anything else is JSON, so `[200, {}, "hi"]` is a JSON array. An untyped endpoint can't return a three-item array that passes, such as `[200, {}, []]`, as JSON. Type its return as an `Array` for that.

### Streaming

`stream_events` keeps a response open and sends [server-sent events](https://html.spec.whatwg.org/multipage/server-sent-events.html), which a browser reads with `EventSource`. Its block runs once the headers are sent, and the response ends when the block does. This endpoint tells every open page when a todo changes:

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
- `ping` sends a comment, which the browser ignores. It keeps a proxy from closing a quiet connection, and it's how a quiet stream finds out that the client has left. So never wait without a limit: ping every 15 seconds or so. The same loop can check that the session is still valid, and end the stream if it isn't.
- **When the client leaves**, a `push` or `ping` soon after raises `Skyward::API::DisconnectedError`, usually the second one. Let it through: it runs your `ensure`s and ends the block, and nothing is logged or reported.

`@feed` is an ordinary object of yours. Here it gives each open stream a queue, and takes it back however the stream ends:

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

A feed like this one reaches only the streams in its own process. With several, publish through something they share, such as PostgreSQL's `NOTIFY`.

`stream_bytes(content_type)` streams anything else, a String at a time, such as an export too large to build first:

```ruby
# @rbs return: Responses::Bytes
def export
  stream_bytes('text/csv', headers: { 'content-disposition' => 'attachment; filename="todos.csv"' }) do |stream|
    @todos.each_page { |page| stream.write(page.map(&:to_csv).join) }
  end
end
```

- **If the block raises**, the client already has its 200, so the exception is logged and passed to `on_error:`, as [Errors](#errors) describes, and the response is cut short. Falcon lets the client see that it's incomplete. Puma only closes the connection, which looks like the end, so finish a download with something the client can check.
- **Hold nothing while you wait.** A stream can stay open for hours, so don't open a transaction around it. Skyward ORM takes a connection only for each statement, so an idle stream holds none. Under Puma each open stream takes one of its threads. Falcon runs each in a fiber, so it suits many open streams better.
- **Falcon doesn't wait for a slow client.** It keeps what you've written in memory until the client reads it.
- `Rack::Deflater` leaves both alone, because `cache-control: no-transform` tells it to: it can't read a streaming body. Falcon still compresses text itself, and sends each chunk on at once. Events also send `no-store`, and `x-accel-buffering: no`, so nginx passes each one on at once. `headers:` replaces any of these.

**Shutting down.** A server waits for open responses before it stops. Falcon kills what's left after a second, and Puma's cluster mode after 30, while Puma's single mode waits for as long as they stay open. End them yourself when it's told to stop, and it exits straight away, while each `EventSource` reconnects to the next process. In `config.ru`:

```ruby
%w[INT TERM].each do |signal|
  previous = trap(signal) do
    Thread.new { FEED.close }
    previous.call if previous.respond_to?(:call)
  end
end
```

Closing the feed closes each stream's queue, which ends its loop once it has sent what's left. `previous` is the server's own handler, and the thread is there because Ruby doesn't let a signal handler lock a mutex.

That covers Falcon, and Puma's single mode. In cluster mode, each Puma worker replaces the `TERM` handler after it loads `config.ru`. So set yours again when its first thread starts, in `config/puma.rb`:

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

A cookie is as locked down as it can be unless you say otherwise, and each keyword sets one attribute:

| Keyword        | Default   | What it does                                                                                                                                                                        |
| -------------- | --------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `max_age:`     | `nil`     | How many seconds it lasts. Without it or `expires:`, it lasts until the browser closes, and `max_age: 0` deletes it.                                                                |
| `expires:`     | `nil`     | The `Time` it lasts until. A browser given both uses `max_age:`.                                                                                                                    |
| `domain:`      | `nil`     | `nil` sends it only to the host that set it. A domain sends it to that domain and all its subdomains.                                                                               |
| `path:`        | `'/'`     | Sends it only to this path and those under it.                                                                                                                                      |
| `secure:`      | `true`    | Sends it only over HTTPS (most browsers also allow `http://localhost`).                                                                                                             |
| `http_only:`   | `true`    | Hides it from JavaScript.                                                                                                                                                           |
| `same_site:`   | `:strict` | `:strict` leaves it out of every request that another site starts, a followed link included. `:lax` sends it when someone follows a link to your app, and `:none` with any request. |
| `partitioned:` | `false`   | Keeps a separate cookie for each site that embeds your app. It's sent there only with `same_site: :none`.                                                                           |

- Start the name with `__Host-`, and a browser refuses a cookie of that name from anything but your host over HTTPS, so another subdomain can't replace it. The prefix is part of the name, so read it with `request.cookies['__Host-session']`.
- A browser silently drops a cookie whose attributes contradict each other: a `__Host-` name needs the default `domain:`, `path:` and `secure:`, and `same_site: :none` and `partitioned: true` each need `secure: true`.
- To delete a cookie, give the `domain:`, `path:` and `partitioned:` you set it with. With any other, it's a different cookie.
- The value is percent-encoded, and `request.cookies` decodes it. It isn't signed or encrypted, so store a random token rather than anything a user mustn't change or see.

To set several cookies in one response, pass an Array:

```ruby
def sign_in(body:)
  session = @sessions.start(body)
  no_content headers: {
    'set-cookie' => [
      cookie('__Host-session', session.token),
      cookie('theme', session.theme, max_age: 365 * 24 * 60 * 60, http_only: false)
    ]
  }
end
```

---

## Types

Everything above works without types. Add a signature and:

- `"42"` in the path becomes `42` when the signature says `Integer`.
- A body that doesn't match its type gets a 422 saying exactly what's wrong, before your method runs.
- The signature becomes the OpenAPI operation, with every response it can return.
- Steep checks your handlers like any other Ruby, because that's all they are.

Signatures are plain [RBS](https://github.com/ruby/rbs). Write them inline with [rbs-inline](https://github.com/soutaro/rbs-inline), or in `sig/*.rbs` files. Skyward API reads both, from the `.rbs` files under `sig/` (or the directory you pass as `Skyward.app(signatures:)`). `skyward serve`, `skyward routes` and `skyward openapi` regenerate `sig/generated` from your inline annotations first, so you never run rbs-inline yourself. There's no schema DSL to learn and nothing to keep in sync: **the type you write for Steep is the API contract.**

A file whose signatures name Skyward API's types starts with `# @rbs use Skyward::API::*`, so they can write `Responses::NotFound`, `Responses::Created[Todo]` and `Request`: RBS doesn't look names up through the superclass, so without the line even an API class's signatures would need `Skyward::API::Responses::NotFound`. The line reaches only signatures, so Ruby code writes the full name, and so does a `#:` after an expression, which Steep also reads as Ruby.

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

`body:` is now a real `NewTodo`, not a `Hash`. `id:` is an `Integer`. The union return type `Todo | Responses::NotFound` tells the docs this endpoint can answer with a 200 or a 404.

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

Mixing typed and untyped is fine. An endpoint without a signature behaves exactly as described in [Inputs](#inputs) and shows up in the docs with untyped parameters.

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

Skyward API builds the document from:

- **Routes**, which become paths and operations.
- **Signatures**, which become parameters, request bodies, and one response per status of the return type's members, with the content of each media type, `oneOf` the schemas that share one. `Responses::Events[T]` becomes a `text/event-stream` whose schema is one event's `T`, since OpenAPI 3.1 has no way to say there are many, and `Responses::Bytes` becomes `*/*`. A `Skyward::API::rack` member becomes a `default` response with no schema, because its status and content are known only at runtime.
- **The documentation you write in Ruby**, shown below.
- **Classes with typed readers**, such as `Data` classes or Skyward ORM records, which become reusable components.
- **Providers and hooks**, whose responses are added to every endpoint that asks for the provider or that the hook runs before.

### Documenting your API

Documentation is plain Ruby values, written where the thing it describes is declared. Every piece is optional.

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

| Where                          | Says                                    | Becomes                                                            |
| ------------------------------ | --------------------------------------- | ------------------------------------------------------------------ |
| `Skyward.app(title:, version:)` | what the API is                         | the document's `info`, and the heading of `/docs`                  |
| `Skyward.app(description:)`    | more about the API                      | the introduction on `/docs`                                        |
| `description "..."` in a class | what this group of endpoints is for     | its tag's description: a section of `/docs`                        |
| `summary:` on a route          | what the endpoint does, in one line     | the operation's summary                                            |
| `description:` on a route      | anything else a caller needs to know    | the operation's description                                        |

A `summary:` is one line, and Skyward API refuses to boot if it has a line break. A `description:` is Markdown.

Comments are never read, so they never reach your docs, and changing one can't change what you publish.

Docs are served only when you pass `docs: true`, so leave it out to hide them. With it, a route or a static file at `/openapi.json` or `/docs` fails boot. The document and the page at `/docs` are built once, at boot, and the same app always writes the same bytes. The document is your API's contract with the code that calls it. Skyward API doesn't write clients: write the document at build time, and generate a client from it with whatever tooling suits that code:

```sh
$ skyward openapi > openapi.json
```

It needs no database, so CI can run it without one.

### Names in the document

A client generated from the document takes its names from it, so every name is one you chose in Ruby, and stays the same until you change it. Skyward API never guesses a name with English rules, such as singularising `Statuses` into `Status`.

- Each API class is a tag, named by its constant path with `::` as `.`, so `Admin::TodosAPI` is `Admin.TodosAPI`.
- Each operation's ID is its tag and its method, joined by `_`, such as `Admin.TodosAPI_index`. Each operation needs its own, so with `docs: true` Skyward API refuses to boot when two routes name the same method, or one class is mounted twice.
- Each class with typed readers is a schema under `components`, named by its constant path the same way, so `Statuses::Record` is `Statuses.Record`. `Problem` is Skyward API's own, the schema of every problem+json response.

To name a schema yourself, pass `schema_names:`. It needs no change to the class, so it works for Skyward ORM records and other gems' classes too:

```ruby
Skyward.app(docs: true, schema_names: { Statuses::Record => 'Status' }) do |app|
  # mount the app's APIs here
end
```

A schema name has only letters, digits, `.`, `-` and `_`, as OpenAPI requires, and no two schemas share one, including `Problem`. Skyward API refuses to boot otherwise.

A class is one schema, wherever it's used. A nullable field is optional in a request, which can leave it out, and required but nullable in a response, which always writes it, so a class used in both gets the request form.

### The API reference

`/docs` is a small HTML page, titled with `title:`, on which [Scalar](https://github.com/scalar/scalar) renders the document. The page finds the document by a relative URL, so it still works when the app is mounted under a prefix in a larger Rack app: `/api/docs` reads `/api/openapi.json`.

By default the page loads Scalar from the jsDelivr CDN at a pinned version, with a Subresource Integrity hash, so a browser won't run a copy the CDN has changed. `scalar_url:` loads it from anywhere else, such as a copy your app serves itself, so `/docs` works offline, behind a strict Content Security Policy, and when the CDN is down:

```ruby
# public/scalar.js is dist/browser/standalone.js from the @scalar/api-reference package.
Skyward.app(docs: true, scalar_url: '/scalar.js') do |app|
  app.static '/', from: 'public'
  # ...
end
```

A URL you pass gets no integrity hash, because Skyward API can't know it. A relative one, such as `scalar.js`, is found beside `/docs`, like the document. The page has no inline JavaScript, and it turns off Scalar's default web fonts, so with a copy you serve yourself it makes no request to any other host. A Content Security Policy needs to allow only Scalar's source in `script-src`: `'self'` for your own copy, or `https://cdn.jsdelivr.net` for the default. The page also needs `'self'` in `connect-src`, to fetch the document, and `'unsafe-inline'` in `style-src`, because Scalar adds its styles inline.

---

## Building an app

`Skyward.app` is your composition root. It's where real collaborators are created and passed in, and the only place that knows how the pieces fit.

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

```ruby
# config.ru
require_relative 'app'
run App
```

- `mount` attaches an API object at a prefix.
- `use` is ordinary Rack middleware, and takes the same arguments as `Rack::Builder#use`. It wraps the whole app, in declaration order: the first `use` is outermost, wherever it sits among the other calls. For middleware that takes arguments, build it in a block instead, so Steep checks them:

  ```ruby
  app.use Rack::Deflater
  app.use { |next_app| RateLimit.new(next_app, limit: 10) }
  ```

  Given a class, Steep checks only that it makes a Rack app, not the arguments, and refuses a class whose signature requires a block.
- `static` serves files from a directory. Browsers check back for each file on every load, unless `cache_control:` says how long to keep it. A file whose name changes with its contents, such as a bundler's hashed output, can be kept for good:

  ```ruby
  app.static '/assets', from: 'public/assets', cache_control: { public: true, max_age: 31_536_000, immutable: true }
  app.static '/', from: 'public'
  ```

  The first `static` that has a file serves it, so declare `/assets` before a `static` that covers the same files. For a single-page app, `fallback:` also answers its own routes, below.

  `cache_control:` takes the header's directives by their names in snake case: `public`, `private`, `no_cache`, `no_store`, `no_transform`, `must_revalidate`, `proxy_revalidate` and `immutable` are `true` or `false`, and `max_age`, `s_maxage`, `stale_while_revalidate` and `stale_if_error` are seconds. One it doesn't know, or two that contradict each other, such as `public` and `private`, fail boot.
- `Skyward.app` returns a frozen Rack app. Nothing about it changes after boot.

A single-page app routes in the browser, so a reload at `/settings` asks for a file that doesn't exist. Name a file in the directory as `fallback:`, and it answers a page load that no route or file matches:

```ruby
app.static '/', from: 'public', fallback: 'index.html'
```

It answers only a request whose `accept` header names `text/html`, as a browser's does when it opens a page. A script, a stylesheet, an image or a `fetch` doesn't ask for HTML, so a missing one is still a 404, rather than HTML where the browser expects JSON or JavaScript. The fallback is always `no-cache`, whatever `cache_control:` says, so a deploy reaches every route.

Skyward API doesn't build CORS, compression or sessions, because Rack already has them. CORS, for example, is [rack-cors](https://github.com/cyu/rack-cors) through `use`, which answers a preflight `OPTIONS` before it reaches your routes:

```ruby
app.use Rack::Cors do
  allow do
    origins 'https://todos.example'
    resource '*', headers: :any, methods: %i[get post delete]
  end
end
```

---

## Providers

Some inputs don't come from the request directly. The current user is one. Register a provider, and any endpoint that asks for that keyword gets its value:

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

- A provider is anything that responds to `call(request)`, such as an object, a lambda or a method. Pass an instance of a class: a module with `extend self`, or a class with `def self.call`, has no signature Skyward API can read, so boot refuses it.
- If a provider returns a response (like `Skyward::API::Responses::Unauthorized`), the request stops there and your method never runs. Authentication is just a provider.
- Because the provider has a signature, Skyward API knows that every endpoint asking for `current_user:` can respond with a 401, and documents it.
- Provided values never appear as query parameters.

---

## Hooks

A hook is a method that runs before an API class's endpoints, for all of them or for one. Declare it with `before`, above the routes:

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

- Without `only:`, a hook runs before every endpoint in the class, so one you add later can't be public by accident. A public endpoint goes in an API of its own.
- `only:` names one endpoint by its method, as a route's `to:` does. One that no route names fails at boot, since a typo would leave that endpoint unguarded. For two endpoints, declare the hook twice.
- Return a response value, such as `forbidden(detail)`, and the request stops there. Return `nil` and it carries on. Anything else is a 500, so a hook that returns `false` by mistake never lets a request through.
- Hooks run in the order they're declared, before the endpoint's own providers run, the body is read or any input is checked.
- A hook asks for provided values and `request:` with keywords, as an endpoint does. It can't ask for a path parameter, a query parameter or `body:`, because nothing has checked them yet. A provider that several hooks and the endpoint ask for runs once.
- Its signature is checked at boot, and the responses it can return, and those of the providers it asks for, are documented on every endpoint it runs before.
- It's an ordinary method, and can be private.

A subclass runs its parent's hooks before its own. To share a hook between classes with no parent in common, put its method in a module, and declare it in each class that includes the module:

```ruby
# @rbs use Skyward::API::*

# @rbs module-self Skyward::API
module Membership
  private

  # @rbs current_user: User
  # @rbs return: Responses::Forbidden?
  def require_member(current_user:)
    forbidden('Members only') unless current_user.member?
  end
end

class ProjectsAPI < Skyward::API
  include Membership

  before :require_member
end
```

---

## Errors

Skyward API checks your app at boot, so mistakes show up when you start it, not at 3am:

```
Skyward::Core::BootError: TodosAPI#show (GET /todos/:id)
  The route has a path parameter :id, but the method has no `id:` keyword. Add `id:` to the method, or rename the path parameter.

    app/todos_api.rb:12
    get '/:id', to: :show
    ...
    def show(todo_id:)
             ^^^^^^^^
  Did you mean `def show(id:)`?
```

Boot also catches a route that names a method the class doesn't have, a route that shadows another, a hook whose method or `only:` doesn't exist, an unknown type in a signature, and a signature whose keywords differ from the method's. With `strict: true`, it also catches every untyped endpoint: one that has no signature at all, or whose signature types a keyword or the return as `untyped`.

When your code raises at runtime, Skyward API responds with a 500 problem+json that carries the request ID and logs the exception. In development, the response also includes the backtrace. A [stream](#streaming) has already sent its status, so there the exception is logged and the response is cut short.

```json
{
  "type": "about:blank",
  "title": "Internal Server Error",
  "status": 500,
  "request_id": "5f0c6e1a-7a4e-4a43-9a8e-2f1d3c4b5a69"
}
```

To send exceptions to Sentry or a similar service, pass `on_error:`. It's called once per exception, after it's logged, with the exception and the Rack env, and takes anything that responds to `call(exception, env)`:

```ruby
report = ->(exception, env) { Sentry.capture_exception(exception, tags: { request_id: env['skyward.request_id'] }) }

App = Skyward.app(on_error: report) do |app|
  app.mount TodosAPI.new(todos:), at: '/todos'
end
```

If the hook raises, that's logged too, and the client still gets the original 500. A returned error like `not_found` is a response, not an exception, so it's never reported.

The app is in development when `RACK_ENV`, or `APP_ENV` if `RACK_ENV` isn't set, is `development`, as `skyward serve` sets it. Anything else, including neither being set, is production.

---

## Testing

Endpoints are methods on plain objects, so the fastest test is a method call:

```ruby
describe TodosAPI do
  it "answers 404 for a todo that doesn't exist" do
    api = TodosAPI.new(todos: FakeTodos.new)

    assert_instance_of Skyward::API::Responses::NotFound, api.show(id: 404)
  end
end
```

There's no server or Rack in that test. The fake goes in through `initialize`.

When you want the whole stack, including routing, coercion, providers and middleware, use the test client:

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

`Skyward::API::Test.client` works with Minitest and RSpec, and with any Rack app. It reads a [stream](#streaming) to its end, so give the test a source that ends, such as a queue it has already filled and closed.

---

## Production

Without any configuration, you get:

- **Work done at boot.** Routes are compiled into a single matcher, and signatures are compiled into coercers and validators, all at boot. API objects are created once. A request is a route lookup, a coercion and a method call.
- **Bounded request bodies.** A body is read only for an endpoint that takes `body:`, and only up to `Skyward.app(max_body_size:)` bytes, 1 MiB (`1_048_576`) by default. A larger `Content-Length`, or a body that runs past the limit, answers 413 without reading the rest, and a body whose `Content-Type` isn't `application/json` or `*+json` answers 415.
- **Bounded error lists.** A 422 lists at most 1,000 problems, and coercion stops once it has found them. Each message writes its expected type in at most 200 characters, worked out at boot, so a small body can't produce a large response.
- **Bounded coercion.** A union's members only find whether a value fits, without writing errors, and a union nested in several members coerces each value once, so overlapping members don't multiply the cost of coercing a body by the type's depth.
- **Request IDs.** Skyward API honours an incoming `X-Request-Id`, generates one when it's missing, and returns it on every response.
- **Structured logs.** Every request logs one JSON line with its method, path, status, duration and request ID, to standard output. Pass `Skyward.app(logger: ...)` to send it elsewhere: any object with `info(String)` will do, such as a stdlib `Logger` whose formatter writes the message alone, so each line stays one JSON object. `logger: nil` turns logging off.
- **Safe errors.** In production, a 500 never leaks a backtrace or an exception's message.
- **Strict mode.** Use `Skyward.app(strict: true)` and the app refuses to boot if any endpoint is untyped. `SKYWARD_STRICT=1` in the environment turns it on whatever `strict:` says, which is how `skyward check` boots the app.
- **YJIT-friendly.** Hot paths are plain method calls with stable object shapes, with no `instance_exec` and no `method_missing`.

Skyward API doesn't manage processes. Run it under Falcon or Puma like any Rack app.

---

## CLI

Skyward API and Skyward ORM share one `skyward` command. Each adds its own commands to it.

| Command           | Does                                                    |
| ----------------- | ------------------------------------------------------- |
| `skyward serve`   | runs the app in development and reloads on file changes |
| `skyward routes`  | prints every route with its handler and signature       |
| `skyward openapi` | writes the OpenAPI document to stdout                   |
| `skyward check`   | boots the app in strict mode, runs Steep, and checks the generated signatures are current |

```
$ skyward routes
GET     /todos               TodosAPI#index     (?done: bool?, ?limit: Integer) -> Array[Todo]
GET     /todos/:id           TodosAPI#show      (id: Integer) -> (Todo | Responses::NotFound)
POST    /todos               TodosAPI#create    (body: NewTodo) -> Responses::Created[Todo]
POST    /todos/:id/complete  TodosAPI#complete  (id: Integer) -> (Todo | Responses::NotFound)
DELETE  /todos/:id           TodosAPI#destroy   (id: Integer) -> (Responses::NoContent | Responses::NotFound)
```

The executable comes with Skyward Core, which every Skyward gem depends on. It finds each gem's `lib/skyward/<gem>/commands.rb` with `Gem.find_files` and loads it, and that file registers the gem's commands:

```ruby
Skyward::Core::CLI.register('routes', 'List every route and the method that serves it') do |args|
  # ...
end
```

Skyward API's commands run in your app's directory. `skyward serve` runs `config.ru`, and the others load `app.rb`, which assigns `App = Skyward.app { ... }`. Those need no database: under them, Skyward ORM's `Skyward.connect` opens no connection until something queries.

### `skyward check` in CI

Run `skyward check` as a required CI step in every Skyward app. Skyward API reads the signatures you deployed at every boot, and `rbs` stays one of its runtime dependencies in 1.0, as [Skyward Core](../skyward-core/README.md#what-it-owns) explains, so a deploy with stale signatures quietly validates requests against the old contract. `check` is what catches it. It checks three things, in order, and checks all three even after one fails, then exits 1 if any failed:

1. **Signatures.** It runs rbs-inline over the app's Ruby, outside `test/`, `spec/`, `vendor/`, `tmp/` and hidden directories, and fails if the result differs from `sig/generated`, listing the files that differ and the command that regenerates them.
2. **Strict boot.** It loads `app.rb` with `SKYWARD_STRICT=1`, so an untyped endpoint, or any other boot error, fails it. `Skyward.connect` opens no connection there, so it doesn't compare your table classes with the schema: `skyward migrate` does, and so does `Skyward.migrate` in your tests.
3. **Steep.** It runs `steep check` with the app's `Steepfile`, and passes its output through.

It needs rbs-inline and Steep in the app's bundle, and a `Steepfile`:

```ruby
# Gemfile
group :development, :test do
  gem 'rbs-inline', require: false
  gem 'steep', require: false
end
```

```
$ bundle exec skyward check
Signatures: passed
Strict boot: passed
Steep: passed
# Type checking files:
...
No type error detected.
```

---

## Coming from other frameworks

- **Sinatra.** The routes will look familiar. The handler is a named method instead of a block, so you can call it, test it and type it.
- **Rails.** There's no controller instance per request and no `params` hash. Inputs arrive as arguments, and dependencies through `initialize`.
- **FastAPI.** Same idea: the function signature is the API contract. Here it's Ruby, with RBS for the type hints.
- **Grape.** You get the docs without the DSL.

---

## Design principles

1. **Plain Ruby.** An endpoint is a method on a class you wrote, with keyword arguments in and a value out.
2. **Optional types.** Nothing requires a signature. Each one you add gets you coercion, validation, docs and type checking for that endpoint.
3. **One contract.** The signature is the schema, so nothing is written twice.
4. **Responses are values.** You return what happened. Nothing is raised for an ordinary outcome like a 404.
5. **Dependencies are passed in.** Collaborators arrive through `initialize`, and per-request values through providers. Nothing reaches for globals.
6. **Boot does the work.** Mistakes stop the app from booting, and routes and types are compiled once, at boot, instead of on every request.

---

## Status

This README is the spec, and this section lists each part of it that's built, as it lands. Anything it describes that isn't listed here isn't built yet.

- **Route declarations.** An API class subclasses `Skyward::API` and lists its routes with `get`, `post`, `put`, `patch` and `delete`, each with an optional `summary:` and `description:`, describes itself with `description`, and names methods to run first with `before`, as Hooks below describes. A subclass starts with its parent's routes and hooks. A path that doesn't start with `/`, a path parameter that isn't a valid keyword name or appears twice, a `to:` that isn't a Symbol, or a hook whose name or `only:` isn't one raises `ArgumentError` where it's declared. The rest is checked at boot, below.
- **Building an app.** `Skyward.app` yields a builder and returns a frozen Rack app, and the builder is frozen once the block returns. `mount` attaches an API object at a prefix (`at:`, `/` by default), and raises `Skyward::Core::BootError` given anything but a `Skyward::API` instance. One object can be mounted at several prefixes. A request matches a route when its method and whole path match, trailing slash included, with each path parameter matching one non-empty segment, percent-decoded. Routes are compiled into one matcher at boot, and when several routes match a request, the first in mount order, then declaration order, answers. The method is called with its inputs, below, and its return value is answered by its return type, as Responses below describes. A request whose path no route matches gets a 404 problem+json.
- **Checks at boot.** `Skyward.app` loads the RBS signatures under `signatures:` (`"sig"` by default, relative to the current directory) along with Skyward API's own, so an app's signatures can subclass `Skyward::API`. It refuses to boot with a `Skyward::Core::BootError` on the first problem it finds, and the message starts with the route's label, such as `TodosAPI#show (GET /todos/:id)`, or a hook's, as Hooks below describes, then says what's wrong and how to fix it. It refuses a `summary:` with a line break; a route that an earlier one with the same verb, in any mount, matches every path of, as `/todos/:id` does `/todos/new`; a method that isn't public, or that takes positional arguments or `**rest`; a signature whose keywords differ from the method's, in name or in being required, which means it's stale; a path parameter with no keyword of its name; a path parameter whose name is provided; a `request:` keyword typed as anything but `Skyward::API::Request`; a provided keyword whose type isn't its provider's value, as Providers below describes; a type that can't be read; and a path or query keyword typed as a record, a hash, a class, or an array in a path or inside an array. Each endpoint keeps its method type as its signature file writes it, or for an untyped endpoint, below, as rbs-inline would, and its keywords, with each one's name, its source (the path for a path parameter, the body for `body:`, the request for `request:`, and otherwise the query string), whether it's required and its type, keeps the provider of each provided keyword apart from them, in keyword order, and keeps the members of its return type, reading `Skyward::API::Responses::Created[T]` with the type of its value, `Skyward::API::Responses::Events[T]` with the type of its events, the other response values by their class, and `Skyward::API::rack`, or the tuple it names, whose headers may also be `Hash[String, String]`, as a Rack triple, and refusing a `Skyward::API::Responses::Created` or `Skyward::API::Responses::Events` without one. A class or method with no signature, including when there's no `signatures:` directory at all, is an untyped endpoint: each keyword is `untyped`, required as the method requires it, and so is its return type, which is what rbs-inline writes for a method with no annotations. `request:` may be typed `untyped` too, and is still the request. With `Skyward.app(strict: true)`, or with `SKYWARD_STRICT=1` in the environment whatever `strict:` says, once the other checks pass, boot refuses every untyped endpoint, not just the first, each starting with its label: one with no signature, or one whose signature types a keyword or a member of its return type as `untyped`, naming which. `untyped` inside a type, as in `Array[untyped]`, isn't refused, and nor is `request:`. Every line of the problem is indented two spaces, and below it a refusal shows an excerpt of the code at fault, indented four, as Skyward Core renders it, and then a hint, indented two. `get`, `post`, `put`, `patch`, `delete` and `before` record the file and line they're called from, and the route's line has carets under `summary:`'s value for a line break, under the path of both routes for a shadowed one, and under `to:`'s value for a method that isn't public. The `def` has carets under its parameters for positional arguments or `**rest`, under the keyword for a `request:`, provided, path or query keyword's type or a type that can't be read, and under its name for a return type that can't be read. A path parameter that's provided shows the route with carets under the parameter, then the `def` with carets under the keyword. A path parameter with no keyword shows the route, then the `def`, and the hint ``Did you mean `def show(id:)`?``, the `def` line's parameters with the keyword it means renamed: of the keywords the query string would carry, the closest by Ruby's `DidYouMean`, or else the only one that ends in `_<parameter>` or that the parameter ends in `_<keyword>`, as `todo_id:` for `/:id`. The carets go under that keyword, or under the parameters when none is meant, and there's a hint only when the parameter list is written whole on the `def` line. A method that isn't public gets ``index is private. Move it above `private`.`` when the class has a private or protected method of that name, or else `Did you mean to: :index?` naming the closest of the class's own public methods, and a type that can't be read gets Skyward Core's `Did you mean` for a misspelt class name. An RBS error reading the signature shows Skyward Core's excerpt of the RBS and its suggestion. A stale signature, and `strict: true`'s refusals, have no excerpt, and a route or method in a file that can't be read, as from `eval`, gets no excerpt, and no `def` hint.
- **Inputs.** Each endpoint's keywords are compiled into coercers at boot, and filled on each request before the method runs: a path parameter from the path, `body:` from the JSON body, `request:` with the request, below, a provided keyword from its provider, below, and any other keyword from the query string, each but `request:` and a provided keyword coerced to its type. In a path or query, `Integer` matches `-?\d+`, `Float` is parsed with `Float()` and must be finite, and `bool` takes `true`, `false`, `1` and `0`. In a body, a number or boolean must already be one, and an Integer is accepted as a Float. `Date` is `YYYY-MM-DD` and must exist, and `Time` is ISO 8601 with `T`, seconds, an optional fraction and `Z` or `±HH:MM`. `BigDecimal` takes a String of an optional `-`, digits, and an optional `.` and digits (`"12.50"`, `"-3"`, `"0.001"`), the same in a path, a query and a body, and gives `BigDecimal(raw)`. Anything else doesn't fit, an exponent, `NaN` and an empty string included, and so doesn't a JSON number, which is parsed as a `Float` and may have lost digits: `expected BigDecimal (a decimal string, such as "12.50"), got 12.5`. A symbol union takes a symbol's name and gives the Symbol, and a union takes its first member that fits, in declared order. `Array[T]` in a query comes from repeated keys, one value is a one-item array, and `tag[]` is a different key; an `untyped` keyword takes the last value of a key given more than once, and any other keyword given more than once doesn't fit. A record becomes a Hash with Symbol keys, and a class with typed readers is built with `new(**fields)`, both ignoring undeclared keys. `Hash[String, T]` takes a JSON object, empty or not, and coerces each value by `T`, keeping its key a String. An `untyped` path or query value is its String. Each value of a `Hash[String, untyped]` or `Hash[String, untyped?]` is the JSON as it's parsed, with String keys at every level. Any other `untyped` part of a body, such as an untyped endpoint's `body:`, an `untyped` field or an item of `Array[untyped]`, is the JSON as it's parsed, with Symbol keys at every level. An empty query value is a value, so `?limit=` doesn't fit `Integer`. A missing required keyword or field is `nil` when it's nullable, and otherwise `is required`. An absent optional keyword isn't passed, so Ruby's default applies, and an absent optional record field is left out. A request that doesn't fit answers a 422 problem+json titled `Unprocessable Content`, whose `errors` list every problem, up to the first 1,000, after which coercion stops, each with where it is (`path.id`, `query.limit`, `body.priority`, `body.tags[1]`, `body.scores["alice"]`, with a hash's key JSON-quoted so a dot or bracket in it is unambiguous, and a key longer than 200 characters cut to 200, ending `…`) and a message, such as `expected :low | :normal | :high, got "urgent"`, whose expected type, when longer than 200 characters, is cut to 200, ending `…`. A query string with unescaped bytes outside ASCII is a 422 at `query`, and a body that isn't JSON, or isn't UTF-8, is a 422 at `body`. The body is read only for an endpoint with `body:`, as [Production](#production) describes, and a missing or empty one is absent.
- **The request.** An endpoint that takes `request:` is passed a frozen `Skyward::API::Request`, built from the Rack env once on each request, only for an endpoint that takes it or a provided keyword, or that has a hook, and passed even when the keyword has a default. It wraps the env rather than subclassing `Rack::Request`, because Skyward API doesn't depend on Rack. `headers` is a frozen Hash of every `HTTP_` variable in the env, named in lowercase with dashes (`request.headers["authorization"]`), along with `content-type` and `content-length`. `cookies` is a frozen Hash read from the `cookie` header, each value percent-decoded with a `+` left as it is, and the first of two cookies with one name wins. `ip` is the client's address as Rack finds it: the remote address, unless it's a trusted proxy (a loopback or private address, `localhost` or a Unix socket), and otherwise the last `X-Forwarded-For` address that isn't one, or the first when every one is, or the remote address when there's no `X-Forwarded-For`, or `nil` with neither. The `Forwarded` header isn't read. `request_id` is the request's ID, and `env` is the env itself.
- **Providers.** The builder's `provide(name, provider)` registers anything that responds to `call(request)`, such as an object, a lambda or a `Method`, under a Symbol name, and raises `Skyward::Core::BootError` for a name that's already provided, or for `body` or `request`, which Skyward API fills itself. A keyword with a provided name is filled by its provider, never from the query string, and passed even when it has a default. On each request, once a route matches, each provider the endpoint or one of its hooks asks for runs once, the endpoint's own in keyword order, with the request, the same `Skyward::API::Request` that `request:` gets, before the body is read or any input is coerced, so a caller a provider turns away gets its response rather than a 422 that shows the inputs' shape. When a provider returns a response value (`Skyward::API::Responses::NoContent`, `Skyward::API::Responses::BadRequest`, `Skyward::API::Responses::Unauthorized`, `Skyward::API::Responses::Forbidden`, `Skyward::API::Responses::NotFound`, `Skyward::API::Responses::Conflict`, `Skyward::API::Responses::Unprocessable` or `Skyward::API::Responses::Redirect`), no later provider or hook runs, the method never runs, and the value is answered as Responses below describes, written by the provider's return type, or by its own status for a provider with no signature; anything else it returns, `nil`, a `Skyward::API::Responses::Created`, a `Skyward::API::Responses::Events` and a `Skyward::API::Responses::Bytes` included, is the keyword's value. At boot, Skyward API reads the provider's signature: the `call` of its class, which may be inherited, or a `Method`'s own name, in either case read from the module that defines it. A provider whose `call` is defined on a single object, such as a module with `extend self` or a class with `def self.call`, has no signature Skyward API can read, so boot refuses it: provide an instance of a class. The response values in its return type are added to the document's responses of every endpoint that asks for its name, or has a hook that does, and the rest of the return type's members must be exactly the keyword's type's members, compared as RBS types in any order, with a `T?` as `T` and `nil`, so several members are compared as their union, and a return type of only response values matches no keyword; boot refuses a keyword that doesn't match. A provider with no signature, or whose `call` returns `untyped`, as a lambda's does, adds no responses and its value isn't checked. A provider that raises is answered with a 500, as Errors below describes, and so is a typed provider's response value that its return type doesn't list, which raises `Skyward::API::ReturnTypeError` naming the provider. A keyword typed `untyped`, nullable or not, as each of an untyped endpoint's keywords is, takes any provider's value unchecked, since untyped code isn't checked anywhere else, and is still filled by its provider, never from the query string, with the provider's responses still added to the endpoint's. With `strict: true`, a signature that types a provided keyword as `untyped`, nullable or not, is refused like one that types any other keyword so, but a provider with no signature, or whose `call` returns `untyped`, doesn't make the endpoints that ask for it untyped, since `strict:` refuses untyped endpoints, not providers.
- **Hooks.** `before(name, only: nil)` in an API class names a method, public or not, its own or inherited or from a module, to run before every endpoint in the class, or before the one whose method `only:` names, on every route to it. A subclass runs its parent's hooks, those declared after it included, before its own. On each request, once a route matches, the endpoint's hooks run in the order they're declared, each after the providers it asks for, then the endpoint's own providers run, and only then is the body read and any input coerced. Each provider runs once, however many of them ask for it. A hook that returns `nil` carries on. When it returns one of the response values a provider can stop a request with, above, nothing later runs, and the value is answered as Responses below describes. Anything else raises `Skyward::API::ReturnTypeError` naming the hook's class and method, answered with a 500 as Errors below describes, as does a response value that its return type doesn't list. An exception from a hook is a 500 too. At boot, once every provider is read, each mount's hooks are checked before its routes, and the message starts with the class and the hook, such as `ProjectsAPI before :require_member`. Boot refuses a method the class doesn't have, an `only:` that no route's `to:` names, a method that takes positional arguments or `**rest`, a stale signature, a keyword that's neither provided nor `request:`, even one with a default, a provided keyword or `request:` typed as an endpoint's couldn't be, and a return type with a member other than those response values and `nil`. The carets go under the name or `only:`'s value in the declaration, or in the `def` under the parameters, the keyword or the method's name, and the hint names the closest method, routed method or provided name. A hook with no signature, or whose return type is `untyped`, may return any of those response values, and adds none to the document. `strict:` doesn't refuse one, since it refuses untyped endpoints, not hooks. A `HEAD` request runs the GET route's hooks, and no hook runs for a request that no route answers, such as an `OPTIONS`, a 404 or a static file.
- **Responses.** An API's instances have private helpers that return frozen response values, each taking `headers:`, a `Skyward::API::headers`, which is `Hash[String, String | Array[String]]`: `created(value)` returns a `Skyward::API::Responses::Created[T]`, `no_content` a `Skyward::API::Responses::NoContent`, `bad_request(detail)` a `Skyward::API::Responses::BadRequest`, `unauthorized(detail)` a `Skyward::API::Responses::Unauthorized`, `forbidden(detail)` a `Skyward::API::Responses::Forbidden`, `not_found(detail = nil)` a `Skyward::API::Responses::NotFound`, `conflict(detail)` a `Skyward::API::Responses::Conflict`, `unprocessable(detail)` a `Skyward::API::Responses::Unprocessable` and `redirect(to, status: 303)` a `Skyward::API::Responses::Redirect`. `bad_request`, `unauthorized`, `forbidden` and `redirect` are also public module functions on `Skyward`, such as `Skyward.unauthorized("Sign in first")`, for code outside an API class. `redirect` raises `ArgumentError` for a `status:` other than 301, 302, 303, 307 or 308, or a `to` with a line break. Another private helper, `cookie(name, value, max_age: nil, expires: nil, domain: nil, path: "/", secure: true, http_only: true, same_site: :strict, partitioned: false)`, returns a `set-cookie` header's value as a String, with the value percent-encoded, `Domain`, `Max-Age` and `Expires`, a `Time` written in GMT, when they're given, `Path` always, `Secure`, `HttpOnly` and `Partitioned` when they're `true`, and `SameSite` as `Strict`, `Lax` or `None`. It raises `ArgumentError` for a name that isn't an RFC 9110 token, a `domain:` with anything but ASCII letters, digits, dots and hyphens, a `path:` that doesn't start with `/` or has a `;` or anything but printable ASCII, or a `same_site:` other than `:strict`, `:lax` or `:none`. It doesn't check that the attributes agree with each other or with the name's prefix. At boot, each endpoint compiles a serializer for every member of its return type, and a returned value goes to the first member it fits: by class for a class with typed readers and for a response value, and by shape otherwise. A class with typed readers is written by calling each reader it declares, never `to_h`, and a record is read from a Hash by its declared keys, leaving out an optional key that's absent, so nothing undeclared is ever written. Integers, Floats, Strings and booleans are written as JSON, an enum's Symbol as its name, a `Date` as `YYYY-MM-DD`, a `Time` in UTC as ISO 8601 with six fractional digits (`2026-10-18T09:30:00.123456Z`), a `BigDecimal` as a String of its digits with `to_s("F")`, which never uses an exponent and keeps no scale (`"12.5"` for `BigDecimal("12.50")`, `"100.0"`, `"-0.001"`), and `nil` only where the type is nullable. JSON has no `Infinity` or `NaN`, so `Float` fits only a finite Float, and `BigDecimal` only a finite BigDecimal. A `Hash[String, T]` writes each value as `T`, so a value's undeclared fields are dropped too, and String or Symbol keys as strings; a Hash with any other key doesn't fit it. A plain value answers 200 with `content-type: application/json`; `Skyward::API::Responses::Created[T]` answers 201 with its value written as `T`; `Skyward::API::Responses::NoContent` answers 204 with no body; `Skyward::API::Responses::BadRequest`, `Skyward::API::Responses::Unauthorized`, `Skyward::API::Responses::Forbidden`, `Skyward::API::Responses::NotFound`, `Skyward::API::Responses::Conflict` and `Skyward::API::Responses::Unprocessable` answer 400, 401, 403, 404, 409 and 422 with RFC 9457 `application/problem+json`, whose `detail` appears only when given; and `Skyward::API::Responses::Redirect` answers its status with a `location` header and no body. A response value's `headers:` are added to its response, an Array of values as it is, for the server to send as one header each, and Skyward adds no `WWW-Authenticate` to a 401, so pass it in `headers:`. A part typed `untyped` is written as untyped code's is: scalars as themselves, Symbols as their names, dates, times and BigDecimals as above, Hashes and Arrays item by item, and anything else through `to_h`; a return type of `untyped` also answers each response value with its own status. A value, or any part of it, that doesn't fit its type raises `Skyward::API::ReturnTypeError` before anything is written, except an event's data, which is checked as it's pushed, as Streaming below describes, naming the endpoint's label, what came back (a scalar's value, or else only its class) and where, and the type it should have been, so it's answered with a 500 as Errors below describes. Skyward API's signatures declare `Skyward::API::rack` as `[Integer, Hash[String, String | Array[String]], untyped]`, and a member typed with it, or with that tuple written out, whose headers may also be `Hash[String, String]`, takes an Array of an Integer, a Hash and a body, and sends it as given, without checking or rewriting any of it, so a body that streams through `each` or `call` works. An `Array[T]` member is always JSON, even for three items. The request ID is still added to a triple, and `HEAD` drops its body, closing it when it responds to `close`. An untyped endpoint's return type is `untyped`, so it's answered the same way. Where a return type, or a member of one, is `untyped`, an `Array` of exactly three items, an `Integer` from 100 to 599, a `Hash`, and a body that responds to `each` or `call`, is sent as given, as a typed triple is, and anything else as above, so `[200, {}, "hi"]` is a JSON array. `untyped` inside a type, as in `Array[untyped]`, never sends a triple.
- **Streaming.** An API's instances also have the private helpers `stream_events`, which returns a `Skyward::API::Responses::Events[T]`, and `stream_bytes(content_type)`, which returns a `Skyward::API::Responses::Bytes`, each frozen, with its `headers:` and its block. Both answer 200, before the block runs, with a body that responds only to `call`, as Rack 3 defines one. An `Events` sends `content-type: text/event-stream`, `cache-control: no-store, no-transform` and `x-accel-buffering: no`, and a `Bytes` its content type and `cache-control: no-transform`, and `headers:` are added to them, replacing any of the same name. The server then calls the body, on the request's own thread or fiber, and the block is given a `Skyward::API::EventStream[T]` or a `Skyward::API::ByteStream`. `push(data, event: nil, id: nil)` writes an `id:` line and an `event:` line when they're given, then `data` as `T` is written in a response, as JSON on one `data:` line, and raises `ArgumentError` for an `event:` or `id:` with a line break or a null. Data that doesn't fit `T` raises `Skyward::API::ReturnTypeError`, naming where in the `event` it is. `ping` writes a comment, `:`. `write(chunk)` writes a String, and raises `ArgumentError` for anything else. Each is flushed as it's written, and raises `Skyward::API::DisconnectedError` when the server's stream raises any `StandardError`, as it does once the client has gone. The response ends when the block returns, or lets a `DisconnectedError` through, which is neither logged nor reported. Any other `StandardError` from the block is logged and handed to `on_error:`, as Errors below describes, with the env of the request, and the server's stream is closed with it when its `close` takes an error, as Falcon's does, so the client sees an incomplete response. Skyward starts no thread or fiber and sends no `ping` of its own. `HEAD` answers the same headers and never runs the block. A return type of `untyped` answers both, with each event's data written as untyped, and a value whose type has two `Events` members is written by the first.
- **OpenAPI document.** With `Skyward.app(docs: true)`, the app builds its OpenAPI 3.1 document once, at boot, and answers GET and HEAD at `/openapi.json` with it as `application/json`, before any route or static file. The same app always writes the same bytes. Its `info` has `Skyward.app`'s `title:` (`"API"` by default), `version:` (`"0.1.0"` by default) and, when given, `description:`. Each API class is a tag, in mount order, with its `description`, and each route is an operation under its path, with each path parameter as `{name}`, tagged with its class, with its `summary:` and `description:` when given and the operation ID `<Tag>_<method>`; a tag is the class's constant path with `::` as `.`. A path keyword is a required parameter, and a query keyword is a parameter, required when the method requires it and it isn't nullable, whose schema leaves out `null`. `body:` is an `application/json` request body, required on the same terms. Each member of the return type is a response: a plain type a 200 `application/json`, `Skyward::API::Responses::Created[T]` a 201 of `T`, `Skyward::API::Responses::Events[T]` a 200 `text/event-stream` of `T`, `Skyward::API::Responses::Bytes` a 200 `*/*` with no schema, `Skyward::API::Responses::NoContent` a 204, each problem its status with the `Problem` schema as `application/problem+json`, `Skyward::API::Responses::Redirect` a `3XX` with a `location` header, and `Skyward::API::rack` a `default` with no schema. The response values of each provider the endpoint asks for, of each hook that runs before it and of each provider those hooks ask for are its responses too. Members with the same status are one response, with the content of each media type, `oneOf` the schemas of those that share one. `request:` and a provided keyword aren't part of the HTTP contract, so neither is a parameter, schema or component, or counts as an input. An endpoint with other keywords also lists 422, and one with `body:` 413 and 415, and the responses are ordered by status. `Integer`, `Float`, `String` and `bool` are `integer`, `number`, `string` and `boolean`, `Date`, `Time` and `BigDecimal` are strings of format `date`, `date-time` and `decimal`, `untyped` is any value, a literal is a `const`, an enum is a string `enum`, `Array[T]` is an `array` of `T`, `Hash[String, T]` is an `object` whose `additionalProperties` is `T`'s schema, so `{}` for `untyped`, a record is an inline `object` with `required` naming its required keys, a union is `oneOf` its members, and a nullable type adds `null` to its `type`, except that a nullable enum, literal, union, class or `untyped` is `anyOf` it and `null`. A class with typed readers is a `$ref` to an `object` component named by its constant path with `::` as `.`, or by `Skyward.app(schema_names:)`. A nullable field is required in a response but not in a request, and a class reached from any keyword gets the request form. The components are ordered by name, and always include `Problem`, with `type`, `title` and `status` required and an optional `detail` and `errors`. With `docs: true`, boot refuses a route whose path is `/openapi.json`, a static file there, two operations with the same ID (which two routes to one method, or a class mounted twice, have), a schema name with anything but letters, digits, `.`, `-` and `_`, and two types with the same schema name, including `Problem`. An `untyped` path or query keyword is a `string`, since that's all either carries, and an untyped endpoint's body and 200 response are any value, `{}`.
- **API reference.** With `docs: true`, the app also answers GET and HEAD at `/docs`, before any route or static file, with an HTML page built once, at boot, as `text/html; charset=utf-8`. Its title is `Skyward.app`'s `title:`, HTML-escaped. It points Scalar at the document by the relative URL `openapi.json`, so it works under a prefix, and loads Scalar from jsDelivr, as `@scalar/api-reference` 1.75.1's `dist/browser/standalone.js` with its `sha384` integrity hash and `crossorigin="anonymous"`, or else from `Skyward.app(scalar_url:)`, HTML-escaped, with no hash. It has no inline JavaScript: Scalar is configured through `data-url` and `data-configuration`, which turns off its default fonts. Another method at `/docs` is answered as if there were no page, and `/docs/` isn't served. With `docs: true`, boot refuses a route whose path is `/docs`, and a static file there.
- **Request IDs.** The app `Skyward.app` returns gives every request an ID: an incoming `X-Request-Id` of 1 to 200 visible ASCII characters with no spaces, or else a random UUID from `SecureRandom`. The ID is stored in the Rack env as `skyward.request_id` before anything else runs, and every response carries it as `x-request-id`, replacing one the app set.
- **HTTP's own answers.** A path that matches routes only under other methods gets a 405 problem+json with an `allow` header listing the methods of every route matching it, in the order `GET, HEAD, POST, PUT, PATCH, DELETE, OPTIONS`, with `HEAD` wherever there's `GET` and always `OPTIONS`. `HEAD` runs the GET route and answers its status and headers with an empty body. `OPTIONS` on a routed path answers 204 with `allow`, and on any other path 404.
- **`skyward serve`.** Skyward API registers it with the `skyward` command. It runs the current directory's `config.ru`, needing no `app.rb`, under one Falcon process bound to `localhost`, on `PORT` (9292 by default), with `RACK_ENV=development` unless it's already set. It writes no files but `sig/generated`. With no `config.ru`, or no Falcon in the bundle `skyward` runs in, it exits 1 saying what to do. Under `bundle exec` that's the app's bundle; run bare, `skyward` sees every installed gem. It reloads the app when a `.rb`, `.rbs` or `config.ru` file under the directory is added, changed or removed, outside `tmp/`, `log/`, `vendor/`, `node_modules/` and hidden directories such as `.git/` and `.bundle/`, polling modification times at most once every half second. The first request after a change clears the routes, hooks and description of every API class defined in those files, drops those files from `$LOADED_FEATURES` so their `require`s run again, unloads and unregisters each Zeitwerk loader that manages only directories there (so `config.ru` can set it up again), reloads any other Zeitwerk loader with reloading enabled, and builds a new app from `config.ru`. When it starts, it first regenerates `sig/generated` with `Skyward::Core::Signatures::Inline.generate`, using the rbs-inline in that bundle, so the app loads the types the Ruby has now. Then it polls the same files in the background, at most once every half second, and regenerates `sig/generated` as soon as it sees a `.rb` file added, changed or removed, without waiting for a request, so Steep in your editor checks the types you just wrote. The reload still waits for the first request after the change, which regenerates first only if the background hasn't yet: rbs-inline runs once for the `.rb` files as they are, and never twice at once. Without rbs-inline in the bundle, it uses `sig/generated` as it is, runs nothing in the background, and says nothing about it. Regenerating writes only the files whose content changed, so it brings at most one more reload, of `.rbs` files alone, which doesn't regenerate. When rbs-inline fails, `sig/generated` is left as it was. A loader of the app's own needs reloading enabled: Zeitwerk can't unload one without it, or enable it after setup, so the reload fails saying to call `loader.enable_reloading` in development and restart. One reload runs at a time and requests wait for it, while a request in flight finishes on the app it started with. A load that raises, at boot or on a reload, including a `Skyward::Core::BootError` or a `SyntaxError`, answers every request until the next change retries it with the development 500 described under Errors: `type`, `title`, `status`, `detail` and `backtrace`, and an empty body for `HEAD`. So does rbs-inline failing, as a `Skyward::Core::BootError` that carries its output, with an empty `backtrace`. It has no `request_id`, because the app that assigns request IDs is the one that failed to load, and nothing is logged. Only `skyward serve` reloads.
- **`skyward routes` and `skyward openapi`.** Skyward API registers them with the `skyward` command too. Each loads the current directory's `app.rb`, which must assign `App = Skyward.app { ... }`, after regenerating `sig/generated` as `skyward serve` does, or using it as it is without rbs-inline in the bundle. When rbs-inline fails, it exits 1 with rbs-inline's output, without loading `app.rb`. With no `app.rb`, or no `App` that's a Skyward app, it exits 1 naming the file and what it must assign, and a `Skyward::Core::BootError` exits 1 with its message and no backtrace. Both load it inside `Skyward::Core::CLI::BOOT.without_database { ... }`, so `Skyward.connect` opens no connection. `skyward routes` prints a line per endpoint, in mount order and then declaration order: its verb, full path, `Class#method` and its method type as the signature file writes it, with a type wrapped over several lines put on one, or for an untyped endpoint as `(id: untyped, ?done: untyped) -> untyped`. Each column but the last is as wide as its widest entry, then two spaces. An app with no routes prints nothing. `skyward openapi` writes the document the OpenAPI document bullet above describes, as pretty JSON with a trailing newline, whether or not the app passed `docs: true`, so the same app always writes the same bytes. Without `docs: true`, a route or static file at `/openapi.json` or `/docs` doesn't stop it, but the document's other problems exit 1 with their message.
- **`skyward check`.** Skyward API registers it with the `skyward` command. It checks the current directory's app three ways, in this order, writing `Signatures:`, `Strict boot:` or `Steep:` and then `passed` or `failed` as each finishes, followed by what it found, and runs every check even after one fails, then exits 1 if any failed and 0 otherwise. rbs-inline, the boot and Steep each run in a Ruby of their own, in the app's directory, with the gems of the bundle `skyward` runs in, as `skyward serve` describes, and nothing is written to the directory. **Signatures** runs rbs-inline, in its default opt-in mode, which reads only files marked `# rbs_inline: enabled`, over every `.rb` file in the directory outside `test/`, `spec/`, `vendor/`, `tmp/` and hidden directories, into a temporary directory. It fails when there's no `sig/generated`, or when the result differs from it, listing each file under `sig/generated` that's missing, out of date or not generated from any file, and either way gives the rbs-inline command that regenerates `sig/generated`. It also fails when rbs-inline does, with its output. **Strict boot** loads `app.rb` as `skyward routes` does, without a database and without regenerating `sig/generated`, with `SKYWARD_STRICT=1` in the environment, and fails where `skyward routes` would exit 1, with the same message, or on any other error, with its backtrace. It shows the boot's output even when it passes. **Steep** runs `steep check --no-daemon` with the app's `Steepfile`, and passes or fails as Steep does, with its output. Without rbs-inline or Steep in the bundle, or without a `Steepfile`, that check fails saying what to add.
- **The test client.** `Skyward::API::Test.client(app)` drives any object with `call(env)` in-process, with no server, and never loads Minitest or RSpec. Its `get`, `post`, `put`, `patch`, `delete`, `head` and `options` each take a path, which may include a query string. `json:` sends a JSON body with `content-type: application/json`, and without it no body is sent. `headers:` sends request headers by their HTTP names, and `cookies:` sends a Hash as a `cookie` header. Each returns a frozen response with `status`, `headers` as the app returned them, `body` as text, and `json`, the body parsed with Symbol keys when the content type is JSON or `+json` and the body isn't empty, and `nil` otherwise. The client reads the whole body, through `each`, or else through `call` with a stream that collects what's written, and closes it when it responds to `close`.
- **Middleware.** `use` adds Rack middleware, with the same arguments as `Rack::Builder#use`, so CORS comes from rack-cors. Given no class, its block takes the next app and returns the middleware around it, and with neither, it raises `Skyward::Core::BootError`. Middleware wraps the routes in declaration order, the first `use` outermost, wherever it sits relative to `mount`. Request IDs and request logs sit outside it, so a response from middleware still carries an ID and is logged. The stack is built once, at boot, and the app stays frozen, though the middleware objects themselves aren't frozen. Error handling sits outside it too, so an exception from middleware is still answered with a 500.
- **Request logs.** Unless `Skyward.app` is given `logger: nil`, every request logs one JSON object on one line, whatever answered it, including a 404 or a 500: `time` (when the request arrived, ISO 8601 in UTC to the millisecond), `method`, `path` (Rack's `SCRIPT_NAME` and `PATH_INFO`, so never the query string), `status`, `duration_ms` (until the app returns its response, to two decimal places) and `request_id`. It writes to `$stdout`, or calls `info` on the `logger:` it's given.
- **Errors.** A `StandardError` raised inside the app, from an endpoint, serializing its return value, or middleware, is caught just inside the request log, so the request still logs with status 500 and the ID. Other exceptions, like `Interrupt`, aren't caught. The response is a 500 `application/problem+json` with `type`, `title`, `status` and `request_id`, and an empty body for `HEAD`. The exception is logged first, as one JSON line through the `logger:` with `level` (`"error"`), `request_id`, `class`, `message` and `backtrace`, unless `logger: nil`. Then it's handed to `Skyward.app(on_error:)`, anything with `call(exception, env)`; if that raises, its exception is logged the same way and the client still gets the original 500. An exception from a stream's block is logged and handed over the same way, after the request's own log line, but its response has already been sent, as Streaming above describes. In development, when `RACK_ENV`, or else `APP_ENV`, is `development`, the body adds `detail` (the exception's class and message) and `backtrace` (an array of lines). Under `skyward serve`, an app that fails to load or reload answers this development 500 too, without a `request_id`, as the `skyward serve` bullet above says.
- **Static files.** `static` serves a directory's files under a URL prefix, for GET and HEAD, inside the middleware. Its `from:` is resolved against the current directory at boot, and a directory that doesn't exist raises `Skyward::Core::BootError`. A matching route takes precedence over a file, and several `static` calls are tried in order until one has the file. A path routed only under other methods still serves its file to GET and HEAD, and answers the rest with the 405. The prefix itself, or any path ending in `/`, serves that directory's `index.html`. A missing file, a directory without a trailing slash, or a path with a `..` segment, escaped or not, is answered as if there were no `static`: a 404, or a 405 on a path routed under other methods. With `fallback:`, a path relative to `from:`, a GET or HEAD under the prefix that no route and no `static`'s file answers gets that file instead, with a 200 and always `cache-control: no-cache`, even on a path routed under other methods. It answers only a request whose `accept` lists `text/html` itself, in any case and with any parameters but a weight of 0: `*/*`, `text/*` or no `accept` is answered as if there were no fallback. The first `static` with a `fallback:` whose prefix covers the path answers it, and a `fallback:` that isn't a file raises `Skyward::Core::BootError`. A file carries a `content-type` from its extension (`application/octet-stream` when unknown), its `content-length`, `last-modified`, an `etag` built from its modification time in nanoseconds and its size, and `cache-control: no-cache`, or the directives in `cache_control:`, in the order given, and `HEAD` answers them with no body. `cache_control:` is a Hash of RFC 9111's response directives, `immutable`, `stale_while_revalidate` and `stale_if_error`, without `must-understand`, which matters only for statuses `static` never sends. A flag is `true`, or `false` to leave it out, and the rest are whole seconds, 0 or more. These raise `Skyward::Core::BootError`: an unknown directive, any other value, no directives, `private` with `public` or `s_maxage`, `no_store` with `public`, `immutable` or any seconds, `no_cache` with `immutable` or any seconds, and `must_revalidate` with `stale_while_revalidate` or `stale_if_error`. Seconds of 0 contradict nothing. A matching `If-None-Match`, or an `If-Modified-Since` no earlier than the modification time, answers 304 with no body.
