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
- `sig/generated/` holds the type signatures, so Steep can check your code. `bundle exec skyward signatures` generates it, and `skyward serve` keeps it current, so you never edit it by hand.

## 4. Add a table class

A todo is a title and whether it's done. Its code goes in `modules/todos/`, and file paths match constant names, so the table class is `Todos::Record`. Each `field` is a column, and each row comes back as a frozen instance of the class:

```ruby
# modules/todos/record.rb
# frozen_string_literal: true

class Todos::Record < Skyward::ORM::Record
  table :todos

  field :id, :integer, description: "The todo's id."
  field :title, :string, description: 'What needs doing.', length: 1..200, example: 'Buy milk'
  field :done, :boolean, description: "Whether it's been ticked off.", default: false
end
```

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

## 6. Add an API

The endpoints go in `Todos::API`, each route directly above its method:

```ruby
# modules/todos/api.rb
# frozen_string_literal: true

# rbs_inline: enabled

class Todos::API < Skyward::API
  description 'Things to do, and the satisfaction of ticking them off.'

  NewTodo = Skyward.data do
    pick Todos::Record, :title
  end

  Page = Skyward.data do
    field :limit, :integer, description: 'How many to return.', default: 50, range: 1..200
  end

  # @rbs @todos: singleton(Todos::Record)

  # @rbs todos: singleton(Todos::Record)
  # @rbs return: void
  def initialize(todos:)
    super()
    @todos = todos
  end

  get '/', query: Page, returns: [Todos::Record], summary: 'List todos, newest first.'
  def index(limit:) = @todos.order(id: :desc).limit(limit).run

  get '/:id', returns: Todos::Record, or: :not_found, summary: 'Fetch a single todo.'
  def show(id:) = @todos.find_by(id: id.to_i) || not_found

  post '/', body: NewTodo, returns: created(Todos::Record), summary: 'Create a todo.'
  def create(body:) = created @todos.insert(**body.to_h).returning(Todos::Record).run!

  post '/:id/complete', returns: Todos::Record, or: :not_found, summary: 'Mark a todo as done.'
  def complete(id:) = @todos.where(id: id.to_i).update(done: true).returning(Todos::Record).run!.first || not_found
end
```

`NewTodo` picks the table's `title`, with its description and its limit of 200 characters, so you define each field once. Skyward checks a request against its route before your method runs. A path parameter such as `id:` is always a String, which the method converts.

The `# @rbs` comments give Steep the types of what `initialize` takes, and `# rbs_inline: enabled` turns them on for the file.

A query does nothing until `run`, apart from a read such as `find_by` that runs itself. A write's `run` returns how many rows it changed, unless `returning` asks for the rows, so `returning(Todos::Record)` makes the insert return the new todo. `run!` raises if the database refuses the write.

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
GET   /up                  HealthAPI#show       () -> HealthAPI::Health
GET   /todos               Todos::API#index     (limit: Integer) -> Array[Todos::Record]
GET   /todos/:id           Todos::API#show      (id: String) -> (Todos::Record | Responses::NotFound)
POST  /todos               Todos::API#create    (body: Todos::API::NewTodo) -> Responses::Created[Todos::Record]
POST  /todos/:id/complete  Todos::API#complete  (id: String) -> (Todos::Record | Responses::NotFound)
```

## 8. Test it

An endpoint is a method on a plain object, so its test calls it:

```ruby
# test/modules/todos/api_test.rb
# frozen_string_literal: true

require 'test_helper'

describe Todos::API do
  let(:api) { Todos::API.new(todos: Todos::Record) }

  def create(title = 'Ship it') = Todos::Record.insert(title:).returning(Todos::Record).run!

  describe '#index' do
    it 'lists the newest todo first' do
      %w[First Second].each { |title| create(title) }

      assert_equal %w[Second First], api.index(limit: 50).map(&:title)
    end

    it 'lists at most limit todos' do
      %w[First Second].each { |title| create(title) }

      assert_equal %w[Second], api.index(limit: 1).map(&:title)
    end
  end

  describe '#show' do
    it 'answers the todo' do
      todo = create

      assert_equal todo, api.show(id: todo.id.to_s)
    end

    it "answers 404 for a todo that doesn't exist" do
      assert_instance_of Skyward::API::Responses::NotFound, api.show(id: '0')
    end
  end

  describe '#create' do
    it 'answers the new todo, created' do
      todo = api.create(body: Todos::API::NewTodo.new(title: 'Ship it')).value

      assert_equal Todos::Record.find_by(id: todo.id), todo
    end
  end

  describe '#complete' do
    it 'answers the todo, done' do
      todo = create

      assert_equal todo.with(done: true), api.complete(id: todo.id.to_s)
    end

    it "answers 404 for a todo that doesn't exist" do
      assert_instance_of Skyward::API::Responses::NotFound, api.complete(id: '0')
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

`bin/ci` runs the tests, checks that the signatures are current and type-checks the code with Steep. You added some code, so generate its signatures first, and commit them:

```sh
$ bundle exec skyward signatures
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
$ curl 'localhost:9292/todos?limit=abc'
{"type":"about:blank","title":"Unprocessable Content","status":422,"errors":[{"at":"query.limit","message":"expected Integer, got \"abc\""}]}
$ curl -X POST localhost:9292/todos -H "content-type: application/json" -d '{"title":""}'
{"type":"about:blank","title":"Unprocessable Content","status":422,"errors":[{"at":"body.title","message":"expected a length of 1 to 200, got 0"}]}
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
