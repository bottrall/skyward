# Skyward

Typed JSON APIs in Ruby. You define each field once, and Skyward validates requests against it, publishes it as OpenAPI, writes your database migrations from it and type-checks your code.

> [!CAUTION]
> Skyward is pre-1.0. Any release may change the API, so don't run it in production yet.

## What it looks like

A table is a class, and each of its fields is a column:

```ruby
class Todo < Skyward::ORM::Record
  table :todos

  field :id, :integer, description: "The todo's id."
  field :title, :string, description: 'What needs doing.'
  field :priority, enum(:low, :normal, :high), description: 'How soon it matters.', default: :normal
  field :done, :boolean, description: "Whether it's been ticked off.", default: false
end
```

You don't write its migration. Skyward compares the class with the database and writes the SQL:

```
$ skyward migration create_todos
Todo has no table yet:
  + todos  4 columns, 1 check
Wrote db/migrate/20261110030311_create_todos.sql. Review it, then run `skyward migrate`.
```

An endpoint is a method, and the route above it is the API contract:

```ruby
NewTodo = Skyward.data do
  pick Todo, :title, :priority
end

class TodosAPI < Skyward::API
  get '/todos/:id', returns: Todo, or: :not_found, summary: 'Fetch a todo.'
  def show(id:) = Todo.find_by(id: id.to_i) || not_found

  post '/todos', body: NewTodo, returns: created(Todo), summary: 'Create a todo.'
  def create(body:) = created Todo.into(Todo).insert!(**body.to_h)
end
```

A request that doesn't match the route never reaches your method:

```
$ curl --json '{"title": "Ship it", "priority": "urgent"}' localhost:9292/todos
{"type":"about:blank","title":"Unprocessable Content","status":422,"errors":[{"at":"body.priority","message":"expected :low | :normal | :high, got \"urgent\""}]}
```

The same routes and fields are your OpenAPI 3.1 document at `/openapi.json`, with an API reference at `/docs`, and [Steep](https://github.com/soutaro/steep) type-checks your methods against them. The app won't boot if the database doesn't match the class.

## Try it

```sh
$ gem install skyward
$ skyward new todos
$ cd todos && bin/setup
$ bundle exec skyward serve   # http://localhost:9292/docs
```

[The getting-started guide](docs/getting-started.md) goes from there to your first resource. If you're an agent, start at [`llms.txt`](llms.txt).

## The gems

| Gem | What it is |
| --- | --- |
| [`skyward-api`](skyward-api/README.md) | The web framework: endpoints are methods, and their routes validate requests and become the OpenAPI document. |
| [`skyward-orm`](skyward-orm/README.md) | The ORM, for PostgreSQL and SQLite: a class is a table, its rows are frozen values, and migrations are written from the class. |
| [`skyward`](skyward/README.md) | Both, plus `skyward new`. |

The API and the ORM each work without the other.

## Ruby

Skyward supports every Ruby that isn't end-of-life (3.3 and later, as of November 2026).

## Contributing

See [`CONTRIBUTING.md`](CONTRIBUTING.md). Security reports go through [`SECURITY.md`](SECURITY.md).

## License

[MIT](LICENSE).
