# Getting started with Skyward

This guide takes you from installing Skyward to a running, tested, documented API. You start from the blank app `skyward new` writes and build a resource in it, todos, from nothing.

## 1. Install Skyward

You need Ruby 3.3 or later.

```sh
$ gem install skyward
```

## 2. Create an app

```sh
$ skyward new todos
```

Then set it up:

```sh
$ cd todos
$ bin/setup
```

## 3. A tour of the app

- `app.rb` builds the app and wires each API to what it needs.
- `modules/` is where your code goes, one directory per resource.
- `boot.rb` loads `lib/` and `modules/`, and connects to the database: `DATABASE_URL` if it's set, and otherwise SQLite at `db/todos.sqlite3`.
- `sig/generated/` holds the type signatures, generated from the `#:` and `# @rbs` comments in the Ruby. `skyward serve`, `skyward migration` and the other commands that read types regenerate it first, so you never edit or regenerate it by hand.

## 4. Add a table class

A todo is a title and whether it's done. Its code goes in `modules/todos/`, and file paths match constant names, so the table class is `Todos::Record`. First declare the `Todos` module, in a file of its own, so it has a signature too:

```ruby
# modules/todos.rb
# frozen_string_literal: true

# rbs_inline: enabled

module Todos
end
```

Then the table class. Each typed `attr_reader` is a column, and each row comes back as a frozen instance of the class:

```ruby
# modules/todos/record.rb
# frozen_string_literal: true

# rbs_inline: enabled

class Todos::Record < Skyward::ORM::Record
  table :todos
  default done: false
  check :title, length: 1..200

  # @dynamic id, title, done
  attr_reader :id     #: Integer
  attr_reader :title  #: String
  attr_reader :done   #: bool
end
```

The `# @dynamic` line lists the columns for Steep, which doesn't count an `attr_reader` as defining a method.

## 5. Migrate the database

Skyward writes the migration for you, by comparing the table class with the database:

```sh
$ bundle exec skyward migration create_todos
Todos::Record has no table yet:
  + todos  3 columns, 1 check
Wrote db/migrate/20261110050204_create_todos.sql. Review it, then run `skyward migrate`.
```

Review the SQL before you run it:

```sql
-- db/migrate/20261110050204_create_todos.sql
CREATE TABLE "todos" (
  "id"     INTEGER CONSTRAINT "todos_pkey" PRIMARY KEY,
  "title"  TEXT    NOT NULL CONSTRAINT "todos_title_check" CHECK (length("title") BETWEEN 1 AND 200),
  "done"   INTEGER NOT NULL DEFAULT 0
);

-- down
DROP TABLE "todos";
```

Then run it:

```sh
$ bundle exec skyward migrate
Migrated 20261110050204
```

## 6. Add a typed API

The endpoints go in `Todos::API`:

```ruby
# modules/todos/api.rb
# frozen_string_literal: true

# rbs_inline: enabled

# @rbs use Skyward::API::*

class Todos::API < Skyward::API
  description 'Things to do, and the satisfaction of ticking them off.'

  get  '/',             to: :index,    summary: 'List todos, newest first.'
  get  '/:id',          to: :show,     summary: 'Fetch a single todo.'
  post '/',             to: :create,   summary: 'Create a todo.'
  post '/:id/complete', to: :complete, summary: 'Mark a todo as done.'

  NewTodo = Data.define(
    :title #: String
  )

  # @rbs @todos: singleton(Todos::Record)

  # @rbs todos: singleton(Todos::Record)
  # @rbs return: void
  def initialize(todos:)
    super()
    @todos = todos
  end

  # @rbs limit: Integer
  # @rbs return: Array[Todos::Record]
  def index(limit: 50)
    @todos.order(id: :desc).limit(limit).to_a
  end

  # @rbs id: Integer
  # @rbs return: Todos::Record | Responses::NotFound
  def show(id:)
    @todos.find_by(id:) || not_found
  end

  # @rbs body: NewTodo
  # @rbs return: Responses::Created[Todos::Record] | Responses::Unprocessable
  def create(body:)
    todo = @todos.into(Todos::Record).insert(title: body.title)
    case todo
    when Todos::Record then created todo
    else unprocessable 'A title needs 1 to 200 characters'
    end
  end

  # @rbs id: Integer
  # @rbs return: Todos::Record | Responses::NotFound
  def complete(id:)
    @todos.where(id:).into(Todos::Record).update!(done: true).first || not_found
  end
end
```

`id: Integer` makes Skyward turn the `"1"` in `/todos/1` into `1`, and answer 422 for `/todos/abc` before the method runs. `limit: 50` has a default, so it's an optional query parameter, and `body: NewTodo` is the JSON request body, checked against `NewTodo` before `create` runs.

A write returns how many rows it changed, unless `into` names the rows to return. So `into(Todos::Record)` makes `insert` return the new todo, or a `Skyward::ORM::Violation` when the database refuses it, as it does an empty title.

## 7. Mount it

Mount the API in `app.rb`, at `/todos`, and pass it the table class:

```ruby
# app.rb
# frozen_string_literal: true

# rbs_inline: enabled

require_relative 'boot'

App = Skyward.app(docs: true, title: 'Todos') do |app|
  app.mount HealthAPI.new
  app.mount Todos::API.new(todos: Todos::Record), at: '/todos'
end #: Skyward::API::_RackApp
```

List the routes:

```sh
$ bundle exec skyward routes
GET   /up                  HealthAPI#show       () -> { status: "ok" }
GET   /todos               Todos::API#index     (?limit: Integer) -> Array[Todos::Record]
GET   /todos/:id           Todos::API#show      (id: Integer) -> (Todos::Record | Responses::NotFound)
POST  /todos               Todos::API#create    (body: NewTodo) -> (Responses::Created[Todos::Record] | Responses::Unprocessable)
POST  /todos/:id/complete  Todos::API#complete  (id: Integer) -> (Todos::Record | Responses::NotFound)
```

## 8. Test it

An endpoint is a method on a plain object, so its test calls it:

```ruby
# test/modules/todos/api_test.rb
# frozen_string_literal: true

require 'test_helper'

describe Todos::API do
  let(:api) { Todos::API.new(todos: Todos::Record) }

  def create(title = 'Ship it') = Todos::Record.into(Todos::Record).insert!(title:)

  describe '#index' do
    it 'lists the newest todo first' do
      %w[First Second].each { |title| create(title) }

      assert_equal %w[Second First], api.index.map(&:title)
    end

    it 'lists at most limit todos' do
      %w[First Second].each { |title| create(title) }

      assert_equal %w[Second], api.index(limit: 1).map(&:title)
    end
  end

  describe '#show' do
    it 'answers the todo' do
      todo = create

      assert_equal todo, api.show(id: todo.id)
    end

    it "answers 404 for a todo that doesn't exist" do
      assert_instance_of Skyward::API::Responses::NotFound, api.show(id: 0)
    end
  end

  describe '#create' do
    it 'answers the new todo, created' do
      todo = api.create(body: Todos::API::NewTodo.new(title: 'Ship it')).value

      assert_equal Todos::Record.find_by(id: todo.id), todo
    end

    it "answers 422 for a title that's empty" do
      response = api.create(body: Todos::API::NewTodo.new(title: ''))

      assert_instance_of Skyward::API::Responses::Unprocessable, response
    end
  end

  describe '#complete' do
    it 'answers the todo, done' do
      todo = create

      assert_equal todo.with(done: true), api.complete(id: todo.id)
    end

    it "answers 404 for a todo that doesn't exist" do
      assert_instance_of Skyward::API::Responses::NotFound, api.complete(id: 0)
    end
  end
end
```

In `test/app_test.rb`, test that `Todos::API` is mounted, inside `describe "App"`:

```ruby
describe 'GET /todos' do
  it 'serves Todos::API' do
    response = client.get('/todos')

    assert_equal [200, []], [response.status, response.json]
  end
end
```

Then add `Todos::API`'s paths to the list the `/openapi.json` test expects:

```ruby
assert_equal %i[/up /todos /todos/{id} /todos/{id}/complete], paths
```

Run them:

```sh
$ bin/test
```

## 9. Run CI

`bin/ci` checks that the signatures are current, runs the tests, boots the app in strict mode, so an endpoint without types fails it, and type-checks the code with Steep:

```sh
$ bin/ci
```

## 10. Run it

```sh
$ bundle exec skyward serve
```

It serves the app on port 9292, or on `PORT` if you set it, and reloads it whenever you change a file. In another terminal, create a todo:

```sh
$ curl -i -X POST localhost:9292/todos -H "content-type: application/json" -d '{"title":"Buy milk"}'
HTTP/1.1 201 Created
content-type: application/json
x-request-id: 2e444adb-8ca9-4ee3-9c3c-494e26e51c05
vary: accept-encoding
content-length: 40

{"id":1,"title":"Buy milk","done":false}
```

List the todos, mark it as done, and fetch it:

```sh
$ curl localhost:9292/todos
[{"id":1,"title":"Buy milk","done":false}]
$ curl -X POST localhost:9292/todos/1/complete
{"id":1,"title":"Buy milk","done":true}
$ curl localhost:9292/todos/1
{"id":1,"title":"Buy milk","done":true}
```

Send some requests that don't fit:

```sh
$ curl -X POST localhost:9292/todos/42/complete
{"type":"about:blank","title":"Not Found","status":404}
$ curl -X POST localhost:9292/todos/abc/complete
{"type":"about:blank","title":"Unprocessable Content","status":422,"errors":[{"at":"path.id","message":"expected Integer, got \"abc\""}]}
$ curl -X POST localhost:9292/todos -H "content-type: application/json" -d '{"title":""}'
{"type":"about:blank","title":"Unprocessable Content","status":422,"detail":"A title needs 1 to 200 characters"}
```

Now open <http://localhost:9292/docs> in your browser.

## 11. Hand the API to its consumers

Write the OpenAPI document to a file:

```sh
$ bundle exec skyward openapi > openapi.json
```

Each consumer generates its own client from it, for example with [OpenAPI Generator](https://openapi-generator.tech):

```sh
$ docker run --rm -v "$PWD:/local" openapitools/openapi-generator-cli generate -i /local/openapi.json -g typescript-fetch -o /local/client
```

## Next

- [Skyward API](../skyward-api/README.md)
- [Skyward ORM](../skyward-orm/README.md)
- [`examples/todos`](../examples/todos/README.md), a larger version of this app, and [the same app on PostgreSQL](../examples/todos_postgres/README.md)
