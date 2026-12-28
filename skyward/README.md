# Skyward

> [!CAUTION]
> Skyward is pre-1.0. Any release may change the API, so don't run it in production yet.

This gem installs both halves of Skyward, and adds `skyward new`, which writes an app that uses them:

- [Skyward API](../skyward-api/README.md), a web framework where an endpoint is a method and its RBS signature is the API contract.
- [Skyward ORM](../skyward-orm/README.md), an ORM where a class is a table, its rows are frozen values and its migrations are written for you.

Each works without the other. Add this gem when you want both.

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

`skyward new` writes a blank, working app with one endpoint, typing, tests and CI set up, and runs `bundle install` in it, unless you pass `--skip-bundle`. [`examples/todos`](../examples/todos/README.md) is a worked app to read.

The name is lowercase letters, digits and underscores, starting with a letter.

| Path | Holds |
| --- | --- |
| `Gemfile` | the app's gems: `skyward`, `sqlite3`, Falcon to serve it, and Steep, rbs-inline, Minitest and Rake |
| `boot.rb` | loads `lib/` and `modules/` with Zeitwerk, eager loads them and connects to `DATABASE_URL`, or SQLite at `db/todos.sqlite3` without it |
| `app.rb` | requires `boot.rb` and assigns `App = Skyward.app(docs: true, ...)`, which mounts `HealthAPI`, and is where each API you add is wired to its collaborators |
| `config.ru` | runs `App` |
| `lib/health_api.rb` | `HealthAPI`, the app's one endpoint, `GET /up`, for load balancers and uptime checks |
| `modules/` | empty, for the app's code, one directory per resource |
| `db/migrate/` | empty, for the migrations `skyward migration` writes |
| `sig/generated` | the signatures rbs-inline generates from the app's inline annotations |
| `Steepfile`, `rbs_collection.yaml` | Steep with every diagnostic an error, and the gem signatures it reads |
| `test/` | the tests, each in a transaction that's rolled back, on in-memory SQLite or `TEST_DATABASE_URL` |
| `bin/setup` | installs the gems and the gem signatures, and migrates the database |
| `bin/test` | runs the tests |
| `bin/ci` | regenerates the signatures and fails if they changed, runs the tests, then runs `skyward check` |
| `AGENTS.md` | the app's conventions, for an agent working in it |

```sh
$ cd todos
$ bin/setup
$ bundle exec skyward serve   # http://localhost:9292/docs
```

[The getting-started guide](../docs/getting-started.md) walks through an app step by step, from `skyward new` to a table class, its migration, a typed API mounted in `app.rb`, its tests, `bin/ci`, `skyward serve` and the OpenAPI document.
