# Todos on SQLite

A JSON API for todos, built with [Skyward API](../../skyward-api/README.md) and stored with [Skyward ORM](../../skyward-orm/README.md). [`examples/todos_postgres`](../todos_postgres/README.md) is the same app on PostgreSQL.

## Running it

Run `bin/setup` at the repository's root first. Then, from `examples/todos`:

```sh
bundle exec skyward migrate   # creates db/todos.sqlite3 and its tables
bundle exec skyward serve     # http://localhost:9292/docs
```

`PORT` picks another port for `skyward serve`, and `DATABASE_URL` another SQLite database.

## Testing it

```sh
bundle exec rake test
```

The tests run on an in-memory SQLite database of their own, migrated from empty each run, or on the SQLite database `TEST_DATABASE_URL` names.
