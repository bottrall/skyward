# Running Skyward in production

This guide takes an app `skyward new` wrote and runs it in a container behind a proxy, with a health check, and with its migrations run each time it starts. It uses Docker Compose, Caddy and SQLite on one server, and ends with what changes on [PostgreSQL](#on-postgresql) and [another platform](#on-another-platform). The app is the `todos` one from [the getting-started guide](getting-started.md).

> [!CAUTION]
> Skyward is pre-1.0, and any release may change the API, so don't run it in production yet. If you do anyway, the `Gemfile` that `skyward new` writes pins one exact version: read the [changelog](https://github.com/bottrall/skyward/blob/main/CHANGELOG.md) before you change it.

You add six files, all at the app's root but `bin/start`, and add one line to the `Steepfile`:

| File | Holds |
| --- | --- |
| `falcon.rb` | how Falcon serves the app |
| `bin/start` | what the container runs: the migrations, then Falcon |
| `Dockerfile`, `.dockerignore` | the image, and its health check |
| `compose.yaml` | the app and the proxy, side by side |
| `Caddyfile` | the proxy's domain, and where it sends requests |

## 1. Serve the app with Falcon

`skyward serve` is for development: it reloads the app and listens only on `localhost`. In production, run `falcon host`, which reads `falcon.rb`:

```ruby
# falcon.rb
# frozen_string_literal: true

require 'falcon/environment/rackup'
require 'falcon/environment/server'

service 'todos' do
  include Falcon::Environment::Server
  include Falcon::Environment::Rackup

  url 'http://0.0.0.0:9292'
  count 2
end
```

It serves `config.ru` over plain HTTP, because the proxy handles HTTPS. `count` is how many processes serve it, each with its own copy of the app, and without it Falcon starts one per CPU core.

Falcon has no signatures for the methods `falcon.rb` calls, so tell Steep to skip it, or `bin/ci` fails:

```ruby
# Steepfile
  check '*.rb', 'lib', 'modules'
  ignore 'falcon.rb'
```

Leave `RACK_ENV` unset, or set it to `production`. Only `development` turns on code reloading, and backtraces in a 500.

## 2. Migrate, then start

```bash
#!/usr/bin/env bash
# bin/start
set -e
cd "$(dirname "$0")/.."

bundle exec skyward migrate
exec bundle exec falcon host
```

Make it executable with `chmod +x bin/start`.

`set -e` stops the script when `skyward migrate` fails, so Falcon doesn't start. It fails when a migration does, which is rolled back, and when [a table class doesn't match its table](../skyward-orm/README.md#connecting). That check leaves out defaults, indexes and constraints. `skyward status` compares them, so run it before you deploy, though it can't tell when only a `check`'s rule has changed.

`exec` replaces the shell with Falcon, so Falcon gets the signal that stops the container. It then stops taking requests, and gives the ones it's serving up to 10 seconds to finish.

Containers that start together are safe. Each migration takes a lock, so one container runs it and the others find it done. [Migrations](../skyward-orm/README.md#migrations) has the rest.

## 3. Build the image

```dockerfile
# Dockerfile
FROM ruby:4.0-slim AS base
WORKDIR /app
ENV BUNDLE_DEPLOYMENT=1 BUNDLE_PATH=/usr/local/bundle BUNDLE_WITHOUT=development:test RUBY_YJIT_ENABLE=1

FROM base AS build
RUN apt-get update && apt-get install -y --no-install-recommends build-essential libssl-dev
COPY Gemfile Gemfile.lock ./
RUN bundle install

FROM base
COPY --from=build /usr/local/bundle /usr/local/bundle
COPY . .
RUN useradd --system --create-home app && install -d -o app /data
USER app
EXPOSE 9292
HEALTHCHECK --start-period=60s --start-interval=1s --interval=10s --timeout=3s \
  CMD ["ruby", "-rnet/http", "-e", "exit Net::HTTP.get_response(URI('http://127.0.0.1:9292/up')).is_a?(Net::HTTPOK)"]
CMD ["bin/start"]
```

```
# .dockerignore
/.git
/.bundle
/vendor
/.gem_rbs_collection
/db/*.sqlite3*
```

The image needs `sig/generated`, because Skyward reads the app's types from it at boot. It's committed, so `COPY . .` brings it along. Steep, rbs-inline and the RBS collection stay out: they check the signatures, and `bin/ci` has done that.

### The health check

The check asks for `GET /up`, the endpoint in `lib/health_api.rb`. It answers once Falcon is serving, which is after the migrations have run and the app has connected to the database and checked its table classes against it. It doesn't query the database on each request, so it tells you the app is up, not that the database still is.

A failed check counts for nothing in the first 60 seconds, the `--start-period`, which leaves time for the migrations. Raise it when one takes longer.

## 4. Put a proxy in front

```yaml
# compose.yaml
services:
  app:
    build: .
    environment:
      DATABASE_URL: sqlite:///data/todos.sqlite3
    volumes:
      - data:/data
    restart: unless-stopped

  caddy:
    image: caddy:2
    ports:
      - 80:80
      - 443:443
    volumes:
      - ./Caddyfile:/etc/caddy/Caddyfile:ro
      - caddy:/data
    depends_on:
      app:
        condition: service_healthy
    restart: unless-stopped

volumes:
  data:
  caddy:
```

```
# Caddyfile
todos.example.com {
	reverse_proxy app:9292 {
		lb_try_duration 30s
	}
}
```

Caddy gets the domain's certificate and redirects HTTP to HTTPS. `lb_try_duration` makes it hold a request for up to 30 seconds while the app restarts, rather than answer 502.

The database is on the `data` volume, so it outlives the container. Keep that volume on the server's own disk: SQLite's locks [aren't reliable on a network filesystem](https://www.sqlite.org/howtocorrupt.html#_filesystems_with_broken_or_missing_lock_implementations).

What the app sees through a proxy:

- **The client's address.** `request.ip` is the last public address in `X-Forwarded-For`, as long as the proxy connects from a private one, as Caddy does here. Caddy drops any `X-Forwarded-For` the client sent. With a second proxy in front, such as a CDN, `request.ip` is that proxy's address. If the domain has an AAAA record, also add a top-level `networks:` with `default:` and `enable_ipv6: true` to `compose.yaml`. Without it, Docker passes IPv6 connections to Caddy from its own private address, and that's what `request.ip` is.
- **No published port.** `app` has no `ports:`, so only the proxy can reach it. Keep it that way: Skyward believes the `X-Forwarded-For` of anything that connects from a private address.
- **HTTP, not HTTPS.** Skyward doesn't read `X-Forwarded-Proto`, so mark a cookie `Secure` yourself rather than by the request's scheme.
- **The request ID.** An `X-Request-Id` the proxy or the client sends is the one in the logs and the response. Without one, Skyward makes its own.
- **Compression.** Falcon already compresses responses, so the proxy doesn't need to.

## 5. Deploy

Point the domain at the server, then run this there, for the first deploy and every later one:

```sh
$ docker compose up --build --detach --wait
...
$ docker compose logs app
app-1  | Migrated 20261110050204
...
$ curl https://todos.example.com/up
{"status":"ok"}
```

`--wait` returns once the app is healthy, and exits 1 if it isn't, so a script can tell that a deploy failed. It doesn't check that Caddy is serving, which the `curl` does.

Compose doesn't notice a change to the `Caddyfile`. After one, also run `docker compose restart caddy`.

Compose stops the old container before it starts the new one. When a start fails, the app is down until you deploy a version that works, and `docker compose logs app` says why.

Deploying the previous version again doesn't undo its successor's migrations. `skyward migrate` ignores a migration whose file is gone, so the old code runs on the new schema, which works as long as the migration only added to it.

## On PostgreSQL

In the `Gemfile`, replace `sqlite3` with `gem 'pg', '~> 1.6'`. Set `DATABASE_URL` to a PostgreSQL database in development too, then delete the migrations in `db/migrate` and generate a new one with `skyward migration`, since their SQL is written for the database the app connects to. PostgreSQL starts empty: nothing copies the rows from SQLite. The tests and `bin/ci` need PostgreSQL as well: set `TEST_DATABASE_URL` to a database of their own, and in `bin/ci` change the `DATABASE_URL` line to `export DATABASE_URL="$TEST_DATABASE_URL"`.

On the server, keep the URL in a file outside the app's directory, so its password stays out of git and the image:

```
# /etc/todos.env
DATABASE_URL=postgres://user:password@host/todos
```

In `compose.yaml`, replace the app's `environment:` with `env_file: /etc/todos.env`, and drop its `volumes:` and the `data` volume. The `Dockerfile` no longer needs `/data`.

You can then run more than one `app` container. Each process has its own pool of up to 5 connections, which `Skyward.connect`'s `pool:` changes, so PostgreSQL needs room for containers × `count` × `pool`.

## On another platform

The image runs anywhere that runs containers. Point the platform's health check at `GET /up` on port 9292, and give it time for the migrations before it counts a failure.

Many platforms, such as Kubernetes and Kamal, start the new container beside the old one and send it requests once it's healthy. A failed start then costs nothing, because the old container keeps serving. But the migrations run while the old code is still in use, so each has to work with both:

- **Add in one deploy.** The old code ignores a new table or column. A new required column needs a default, for the rows the old code inserts.
- **Remove in a later one.** Give a required column a default, stop naming it, then drop it once no running code does. A rename is an add, a copy and a drop.
- **On SQLite, keep migrations quick.** Both containers have to be on one server, sharing the volume, and a write waits up to 5 seconds for a migration to finish before it fails.
