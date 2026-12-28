# Skyward

> [!CAUTION]
> Skyward is pre-1.0. Any release may change the API, so don't run it in production yet.

This gem installs both halves of Skyward, and adds `skyward new`, which writes an app that uses them:

- [Skyward API](../skyward-api/README.md), a web framework where an endpoint is a method and the route above it is the API contract.
- [Skyward ORM](../skyward-orm/README.md), an ORM where a class is a table, its rows are frozen values and its migrations are written for you.

## Install

```ruby
# Gemfile
gem 'skyward'
```

```ruby
require 'skyward' # requires skyward/api and skyward/orm
```

Skyward supports every Ruby that isn't end-of-life (3.3 and later, as of November 2026).

## Starting an app

```sh
$ skyward new todos
```

```sh
$ cd todos
$ bin/setup
$ bundle exec skyward serve   # http://localhost:9292/docs
```

Next: [the getting-started guide](../docs/getting-started.md), or [`examples/todos`](../examples/todos/README.md), a complete app.
