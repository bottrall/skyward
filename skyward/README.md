# Skyward

> [!CAUTION]
> Skyward is pre-1.0. Everything this README describes is built, as [Status](#status) lists, but parts of the [Skyward API](../skyward-api/README.md#status) and [Skyward ORM](../skyward-orm/README.md#status) specs aren't yet. Any release may change the API, so don't run it in production yet.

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

`skyward new` writes a blank, working app: `app.rb` and `boot.rb`, one endpoint, a `Steepfile` with typing set up, tests, `bin/ci`, and an `AGENTS.md` that teaches an agent working in the app its conventions. It has no resource to copy: [`examples/todos`](../examples/todos/README.md) is a worked one to read. Then it runs `bundle install` in the app, unless you pass `--skip-bundle`.

The name is lowercase letters, digits and underscores, starting with a letter, so it names the app's directory and, camelized, its title (`my_app` is `MyApp`). `skyward new` refuses a directory that already has files in it.

| Path | Holds |
| --- | --- |
| `Gemfile` | `skyward` at the version that wrote the app, `sqlite3`, Falcon to serve the app in development (`skyward serve`) and in production, and Steep, rbs-inline, Minitest and Rake |
| `boot.rb` | loads `lib/` and `modules/` with Zeitwerk, eager loads them and connects to `DATABASE_URL`, or SQLite at `db/todos.sqlite3` without it |
| `app.rb` | requires `boot.rb` and assigns `App = Skyward.app(docs: true, ...)`, which mounts `HealthAPI`, and is where each API you add is wired to its collaborators |
| `config.ru` | runs `App` |
| `lib/health_api.rb` | `HealthAPI`, the app's one endpoint, `GET /up`, for load balancers and uptime checks |
| `modules/` | empty, for the app's code, one directory per resource |
| `db/migrate/` | empty, for the migrations `skyward migration` writes |
| `sig/generated` | the signatures rbs-inline generates from the app's inline annotations |
| `Steepfile`, `rbs_collection.yaml` | Steep with every diagnostic an error, and the gem signatures it reads |
| `test/` | a test of `HealthAPI`, which calls its method, and of `App`, which checks over HTTP that it mounts `HealthAPI` at `/up` and serves `/openapi.json` and `/docs`, each in a transaction that's rolled back, on in-memory SQLite or `TEST_DATABASE_URL` |
| `bin/setup` | installs the gems and the gem signatures, and migrates the database |
| `bin/test` | runs the tests |
| `bin/ci` | regenerates the signatures and fails if they changed, runs the tests, then runs `skyward check` on a database of its own |
| `AGENTS.md` | the app's conventions: an endpoint is a method, signatures are generated, outcomes are values matched with `case`/`when`, collaborators are wired in `app.rb`, migrations are generated and reviewed, and `bin/ci` runs before pushing |
| `.gitignore` | the database, the installed gem signatures and the bundle |

```sh
$ cd todos
$ bin/setup
$ bundle exec skyward serve   # http://localhost:9292/docs
```

The app is an API with no frontend. Its consumers generate their clients from its OpenAPI document, at `/openapi.json`.

[The getting-started guide](../docs/getting-started.md) walks through an app step by step, from `skyward new` to a table class, its migration, a typed API mounted in `app.rb`, its tests, `bin/ci`, `skyward serve` and the OpenAPI document. [The production guide](../docs/production.md) then runs that app in a container behind a proxy.

## Status

This README is the spec, and this section lists each part of it that's built, as it lands. `require "skyward"` loads both gems.

- **One reading of each type.** The `skyward` gem's tests hold Skyward API and Skyward ORM to the promise both READMEs make, that a row read from the database and the same class sent as JSON are the same thing, on SQLite and on PostgreSQL. A table class with a column of every type both read (`Integer`, `Float`, `BigDecimal`, `String`, `bool`, `Date`, `Time`, a union of symbols, `Hash[String, untyped]` and an `Array[T]` of each of those but the Hash, a nullable one of each scalar and of the Hash, and a nullable `Array[String]?`) makes the round trip: a row the ORM inserts, returned from an endpoint typed with the class, read back with `Skyward::API::Test.client` and posted to an endpoint that takes the class as `body:`, arrives `==` to the row the database holds, a `Time` with microseconds and a non-UTC offset included, a `BigDecimal` with more digits than a `Float` holds, a `Hash[String, untyped]` that nests an object in an array in an object and holds a Float, an Integer past 64 bits, `null`, `false`, an empty object and a non-ASCII key, and Arrays, an empty one among them, whose Strings hold a comma, a quote, a brace, a backslash and `"NULL"`. The class's OpenAPI component and the ORM's columns agree, field by field, on name, type, an Array's items, nullability and enum values. The types only one gem reads are listed in the test, so teaching either gem a type means updating the list: for now `Hash[String, T]` with any `T` but `untyped`, `Array[T]` of any other `T`, records, classes with typed readers, unions of them and literals are read by Skyward API alone.
- **`skyward new`.** `skyward new NAME` writes the app [Starting an app](#starting-an-app) describes, every file of it from a function of the name alone, then runs `bundle install` in it unless given `--skip-bundle`, outside any bundle `skyward` runs under, so `bundle exec skyward new` installs the app's Gemfile, not the outer one. Run outside a bundle, it installs with the shell's environment as it is, `BUNDLE_` variables included. The app is blank: its one endpoint is `GET /up`, and `modules/` and `db/migrate/` are empty, each holding only a `.keep` so git keeps it. A missing name, more than one, a name that isn't lowercase letters, digits and underscores starting with a letter, or a path that exists and isn't an empty directory prints why and exits 1, writing nothing. The packaging check builds and installs the gems, runs `skyward new demo`, and fails unless the app's own `bin/ci` passes with them, Steep, `skyward check` and `skyward migrate` with no migrations included.
- **The getting-started guide and `llms.txt`.** [`docs/getting-started.md`](../docs/getting-started.md) walks a newcomer from `gem install skyward` to a running, tested, documented API, showing each step's command, code and output, for Skyward 0.3. It starts from the blank app and builds a resource from nothing: a table class, its migration, a typed API mounted in `app.rb`, its tests, `bin/ci`, `skyward serve` and `curl`. Every command in it has been run, in order, on a fresh app. [`llms.txt`](https://github.com/bottrall/skyward/blob/main/llms.txt), at the repository root, points agents at the guides, each gem's README and the `AGENTS.md` that `skyward new` writes, as raw Markdown.
- **The production guide.** [`docs/production.md`](../docs/production.md) takes the getting-started guide's app and runs it under `falcon host` in a container behind Caddy, migrating the database each time it starts, with a health check on `GET /up`, on SQLite or PostgreSQL.
