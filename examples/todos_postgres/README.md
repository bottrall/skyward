# Todos on PostgreSQL

A JSON API for todos, built with [Skyward API](../../skyward-api/README.md) and stored with [Skyward ORM](../../skyward-orm/README.md). It's [`examples/todos`](../todos/README.md) on PostgreSQL.

## Running it

Run `bin/setup` at the repository's root first. The app connects to the PostgreSQL database `DATABASE_URL` names, or to `todos` on a local PostgreSQL without it. One in a container will do:

```sh
docker run -d --rm --name todos-postgres -e POSTGRES_PASSWORD=postgres -p 5432:5432 postgres:17
export DATABASE_URL=postgres://postgres:postgres@localhost:5432/postgres
```

Then, from `examples/todos_postgres`:

```sh
bundle exec skyward migrate   # creates the tables
bundle exec skyward serve     # http://localhost:9292/docs
```

`PORT` picks another port for `skyward serve`.

## Testing it

```sh
bundle exec rake test
```

The tests run on the PostgreSQL database `TEST_DATABASE_URL` names, or on `todos_test` on a local PostgreSQL without it, and migrate it first. In the container above:

```sh
docker exec todos-postgres createdb -U postgres todos_test
TEST_DATABASE_URL=postgres://postgres:postgres@localhost:5432/todos_test bundle exec rake test
```
