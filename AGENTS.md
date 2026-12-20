# Skyward

Four gems: `skyward-core/` (the namespace, the `skyward` command and RBS loading), `skyward-api/` (a web framework), `skyward-orm/` (an ORM) and `skyward/` (installs both, and adds `skyward new`). Each gem's `README.md` is its spec; read it before changing that gem.

## Commands

Everything runs through its `bin/` script, never a tool directly (`rake`, `rubocop`, `steep`, `vitest`, `oxlint`, `tsc`, `vite`, `playwright`).

Don't edit AGENTS.md unless the task asks for it. Its shared sections come from blueprint and change only there.

| Script                        | What it does                                                                                                  |
| ----------------------------- | ------------------------------------------------------------------------------------------------------------- |
| `bin/setup`                   | Install dependencies on a fresh checkout                                                                      |
| `bin/test [paths]`            | Run the tests; pass files to run only those                                                                   |
| `bin/lint [--fix] [paths]`    | Check lint and formatting, and, without paths, fail on any suppression in the repo; `--fix` fixes what it can |
| `bin/typecheck`               | Type-check the code                                                                                           |
| `bin/generate [--watch]`      | Regenerate the generated files; `--watch` keeps them current                                                  |
| `bin/build`                   | Build what the repo ships                                                                                     |
| `bin/bench [names]`           | Run the benchmarks; pass names to run only those whose names start with one                                   |
| `bin/docs [--serve\|--check]` | Build the docs; `--serve` serves them, `--check` checks them                                                  |
| `bin/check`                   | `bin/lint --fix`, `bin/typecheck`, `bin/test`: run before calling a change done                               |
| `bin/ci`                      | Run exactly what CI runs, without fixes: run before pushing                                                   |

## Layout

- Zeitwerk loads every gem, so file paths match constant names, in compact style (`class Skyward::API::Routing::Router`). Each gem's `version.rb` assigns its `VERSION` under the namespace without reopening it, `sig/manual` declares it, and the gemspec reads the version out of the file. release-please bumps `skyward`'s as the package's version file and the other three as extra files, which it finds by their `# x-release-please-version` marker. `Skyward` itself would be `lib/skyward.rb`, which the `skyward` gem owns, so skyward-core defines it in `lib/skyward/namespace.rb`, which its loader ignores.
- Tests are Minitest spec style (`describe`/`it`) and mirror the code they test. Each gem's tests run in that gem's own bundle (its `Gemfile`), so they can't load a gem it doesn't depend on.
- Each gem, each example and the benchmarks has its own `sig/`: `sig/generated` from `bin/generate`, `sig/manual` mirroring where its Ruby is (`lib/` in a gem and the benchmarks; an example's root, which holds its `lib/` and `modules/`), and `sig/_private` for other gems' gaps. `rbs:lint_manual`, part of `bin/typecheck`, fails on a `sig/manual` file with no Ruby counterpart.
- Each gem ships a copy of the root `LICENSE`; `bin/build` fails when one no longer matches it.
- The docs site is built by bearings from the guides `docs-site/manifest.yml` lists: `docs/` and each gem's and example's `README.md`. `docs-site/` holds the manifest, the layout and its assets; `tooling/lib/rbs_inline_lexer.rb` highlights the RBS in a `ruby` block's rbs-inline comments.

### Where a module goes

- **Public names.** `Skyward` holds no constant but the gems' namespaces (`Skyward::Core`, `Skyward::API`, `Skyward::ORM`, and `Skyward::Generator`, the `skyward` gem's) and the `skyward` gem's `VERSION`. A constant the gem's README tells apps to write is public. It lives directly in its gem's namespace (`Skyward::API::Request`), or in a public namespace there when it belongs to a family (`Skyward::API::Responses::NotFound`).
- **The `@rbs use` convention.** An app's file that names a gem's types in RBS starts with `# @rbs use Skyward::API::*` (one line per gem) and writes them relative to it (`Responses::NotFound`, `Request`), because RBS doesn't resolve names through the superclass. Docs and examples do the same. Their Ruby code outside RBS annotations writes public names in full, and so does a `#:` after an expression, which Steep reads as Ruby.
- **Gem roots.** Each gem's root namespace (`Skyward::API`, `Skyward::Core`), its `VERSION`, its `commands.rb` and an error its README names (`Skyward::Core::BootError`, `Skyward::API::ReturnTypeError`) stay at the gem's root.
- **Groups.** Everything else lives in one of its gem's groups, in the table below. A new module goes in the first group whose description fits it. A shared helper that no description fits goes in the first group, in table order, that uses it. When neither places it, add a group and its row in the same PR.
- **Helpers nest.** A module that only one other module uses nests under it (`Skyward::Core::Signatures::Loader`, `Skyward::API::CLI::Serve::Reloader`), unless that user is a gem root or a class apps subclass (`Skyward::ORM::Record`): what only `Skyward.app` or `Record` uses goes in a group.
- **Group names.** Never a top-level constant of Ruby, its default gems or Rack (`JSON`, `Rack`), a name the README tells apps to define (`App`), or a public name in the same gem's namespace (`Request`, `Responses`). An API class subclasses `Skyward::API`, so inside it every constant under `Skyward::API`, or under a module it includes, shadows the app's own constant of that name. A public name is there for the app to write, so its shadowing is accepted; a group's name would only shadow the names an app is likeliest to write there.
- A group whose root file isn't already a module or class gets a file that only declares it (`lib/skyward/api/cli.rb`), so rbs-inline types it.

| Gem | Group | Holds |
| --- | --- | --- |
| core | `Skyward::Core::CLI` | the `skyward` executable's registry and dispatch, and finding and running the executables its commands use |
| core | `Skyward::Core::Signatures` | generating, finding and loading RBS files |
| core | `Skyward::Core::Types` | turning RBS types into values |
| core | `Skyward::Core::Diagnostics` | pointing a boot error at its source: excerpts of Ruby and RBS files, and Did you mean suggestions |
| api | `Skyward::API::Functions` | the functions skyward-api adds to `Skyward`, which `Skyward` extends: `Skyward.app` and the response helpers |
| api | `Skyward::API::Endpoints` | what an API class declares and returns: route declarations and response helpers |
| api | `Skyward::API::Routing` | matching a request to an endpoint |
| api | `Skyward::API::Inputs` | reading and coercing an endpoint's keywords |
| api | `Skyward::API::Serializer` | writing a returned value as the response |
| api | `Skyward::API::OpenAPI` | the OpenAPI document and the API reference page |
| api | `Skyward::API::Middleware` | the Rack middleware `Skyward.app` wraps every app in, and the logger they write to |
| api | `Skyward::API::Assembly` | the parts `Skyward.app` builds the Rack app from, and the app it returns |
| api | `Skyward::API::CLI` | what the `skyward` commands run; `commands.rb` only registers them |
| orm | `Skyward::ORM::Functions` | the functions skyward-orm adds to `Skyward`, which `Skyward` extends: `Skyward.connect`, `using`, `transaction`, `query`, `migrate` and `sql` |
| orm | `Skyward::ORM::Tables` | what a table class declares and the rows it builds: its schema, its column types and its rows' methods |
| orm | `Skyward::ORM::Catalog` | the database's schema as an adapter reads it: its tables, columns, indexes and constraints |
| orm | `Skyward::ORM::Adapters` | what differs between databases: each adapter's connection, SQL types, codec, schema reads and violations |
| orm | `Skyward::ORM::Connection` | the session that holds the current database, the pool, and the connection that reports each statement to `instrument:` |
| orm | `Skyward::ORM::Statements` | the SQL that queries and writes share: quoted names, columns checked against a table class, and the `INSERT` a table class writes |
| orm | `Skyward::ORM::Queries` | what `Query` and `Projection` share: a query's clauses, the SQL built from them and the reads that run it |
| orm | `Skyward::ORM::Migrations` | generating, writing, running and reporting migrations: the diff between table classes and the catalog, its edits and their SQL, and the versions table |
| orm | `Skyward::ORM::CLI` | what the `skyward` commands run; `commands.rb` only registers them |
| skyward | `Skyward::Generator::CLI` | what `skyward new` runs, and the app it writes; `commands.rb` only registers it |

## Workflow

- `bin/test` and `bin/typecheck`, and so `bin/check` and `bin/ci`, need a PostgreSQL at `TEST_POSTGRES_URL`; [CONTRIBUTING.md](CONTRIBUTING.md#postgresql) says how to run one.
- `bin/typecheck` fails when any gem's, example's or the benchmarks' `sig/generated` is out of date with its Ruby. It also runs each example's `skyward check` in the example's own bundle, as an app's CI does.
- PR titles are Conventional Commits with a scope naming the gem (`feat(api): ...`, `fix(orm): ...`, `core`, `skyward`), and become the squash commit on `main`. release-please builds the changelog from them, and a `feat`, `fix`, `perf`, `revert` or `docs` commit, or any breaking one, opens a release PR; other types wait for the next release.
- Build each gem only as far as its README specifies. The gems never require a Skyward gem they don't depend on: `skyward-api` and `skyward-orm` depend on `skyward-core` only, and never on each other.
- Work headless: never open a browser window or GUI app. Start a server on a non-default port, and stop it when you're done.

## Releasing

- The gems release in lockstep: one version, and each pins the others exactly.
- release-please keeps a release PR open that bumps every gem's version, adds the changelog section and updates the lockfiles. Merging it tags the release. `release.yml` then builds the gems once, in an unprivileged job, and publishes exactly those files from the `release` environment with RubyGems trusted publishing; it doesn't re-run CI. Once the gems are published it calls `docs.yml`, which deploys the docs site to the `gh-pages` branch; run that workflow by hand to redeploy between releases. Never edit a version or `CHANGELOG.md` by hand.

## Ruby

- Skyward supports every Ruby that isn't end-of-life, and CI tests each one. Use only what the oldest supported Ruby has: until Ruby 3.3 reaches end-of-life on 31 March 2027, that means no `it` block parameter, so name block parameters.
- Expected outcomes are returned as values (the row, or a symbol naming what went wrong) and matched with `case`/`when`. Steep 2.1 can't type-check `case`/`in`.
- Each gem is its own Steep target, which sees only its own signatures and those of the Skyward gems it depends on.
- Declare instance variables with `# @rbs @name: Type` at the top of the class, not with a private reader.
- The `extend self` re-declaration in `sig/manual/` is `module X; extend ::X; end`.

## Differences from blueprint

Deliberate, so a check against blueprint's `SETUP.md` shouldn't undo them:

- `.github/workflows/deps.yml` passes `safe-paths` to the shared fix workflow, widening its defaults to every gem's and example's `Gemfile.lock` and `sig/`, since each has its own bundle and signatures.
- `SECURITY.md` asks which gem a report affects, and says the four gems release together, so upgrading means upgrading all four.
- `CONTRIBUTING.md` is skyward's own rather than blueprint's shared file: it explains the four gems in one repository, the PostgreSQL that `bin/test` and `bin/typecheck` need, PR titles scoped to a gem, and the lockstep release. It keeps the shared file's `bin/` table, with the scripts skyward has, and code-of-conduct sentence.
- `skyward-orm/sig/manual/pg.rbs` and `sqlite3.rbs` are stubs for other gems' gaps, yet they live in `sig/manual`, not `sig/_private`. skyward-orm's shipped signatures (its adapters' connections) name `PG` and `SQLite3` types, and RBS skips `sig/_private` when an app loads the gem, so the stubs have to ship for the app's Steep to resolve those names. `rbs:lint_manual` lists them in `SHIPPED_STUBS` and lets them through.
- The `## Commands` table adds a `bin/bench` row: `bin/bench` runs the benchmarks, which no blueprint script covers, and `release.yml` attaches a run of it to each release.
- The Ruby test support blueprint keeps in each repo's `test/support/` (`assert_raises_with_message` and the test-order report) lives once in `tooling/test/support/`, which every suite's `test_helper.rb` requires, since each gem, example and the benchmarks has its own suite. Its `assert_raises_with_message` also takes a Regexp, which eight tests pass. Likewise the coverage gate blueprint's Rakefile adds lives in `tooling/lib/coverage_gate.rb`, which `tooling/lib/gem_tasks.rb` requires on a run of a whole suite, and `SigCheck`, which blueprint keeps in `rakelib/`, lives in `tooling/lib/` for the root Rakefile's `rbs:` tasks.

## Code style

- Prefer functional style: enumerable / array methods (`map`, `filter`, `reduce`) over manual loops.
- Favor immutability — return new values rather than mutating arguments. `Bottrall/NoArgumentMutation` and `bottrall/no-argument-mutation` flag the mutating calls they can see.
- Write pure functions where possible; isolate side effects (I/O, DB, network) behind clear boundaries.
- Use a class only when an instance has identity, lifecycle, or mutable state. Otherwise use a module of pure functions. A class whose methods are all static (`self.foo`) is a module wearing pants (`Style/StaticClass` flags it).
- Default to composition — pass collaborators ("has-a") rather than inheriting from a parent ("is-a"). For shared _shape_, use an interface, structural type, or duck typing. Reserve inheritance for genuine "is-a" with shared _implementation_, or framework-mandated parents (`ApplicationRecord`, `Sidekiq::Worker`, custom `Error` subclasses).
- Don't use thrown exceptions for control flow — return an explicit result type, or follow the pattern this repo already uses. Reserve `throw` / `raise` for truly exceptional circumstances: programmer errors, unrecoverable state, framework-level boundaries.
- Never suppress a check. No directive that switches a check off (`rubocop:disable`, `steep:ignore`, `oxlint-disable`, `@ts-expect-error`, `shellcheck disable`, a coverage ignore), and no config that narrows one to some files (`Exclude:` or `Include:` on a cop, an override turning a rule off, a Steepfile `ignore` or looser diagnostics, a coverage `exclude`). Restructure the code until the check passes. If no good shape satisfies a rule, the rule is wrong: stop and ask, and it gets fixed in blueprint. `bin/lint` fails on any suppression anywhere in the repo.
- Ruby idioms: use `partition` rather than `any?` plus `reject`. `Bottrall/EnumeratorShapes` flags `each_with_index.map`, `[*a, *b]` and `[x].compact`. Inline a single-use constant unless its name explains something. Extract a `let` once it has two users.

### Dependency injection

Don't construct or reach for collaborators inside a function or class — accept them as constructor or function parameters, typed as the **smallest interface** that captures what the function actually uses (`Emailer` with a `send` method, not `SendgridEmailService` with its 40-method API). Wire concrete implementations at the **application edge** — `main`, the entry point, a composition root.

Process-wide state (the clock, randomness, `ENV`, globals, `$LOADED_FEATURES`, `ObjectSpace`) is a collaborator: read it at the entry point and pass it in; a parameter's default value may read it. The same goes for data: take the field you read, not the record that holds it. `Bottrall/AmbientState` and `bottrall/ambient-state` flag reads of it outside entry points.

**Smell:** a long parameter list is a sign the unit does too much. Treat it as a question, not a limit: when you add a parameter to a list that's already long, or meet one, work out why it grew. Usually some parameters are only passed through to another call, different parts of the body use different groups of them, or callers always pass some together. Fix the cause: split the unit by responsibility, pass the collaborator that owns the passed-through values, or, if callers already treat a group as one thing, name it as a real concept. Never hide the count in a hash, a `Data` bag or `**options` that exists only to carry the parameters.

**Exempt:** framework globals that ship first-class test seams — Rails `ActiveRecord` (`User.find`, `user.save`), `ActionMailer` (`UserMailer.welcome(user).deliver_later`), `ActiveJob`. The test database, `ActionMailer::TestHelper`, and `perform_enqueued_jobs` already provide the seam DI exists to create, so calling them in place costs none of the testability or swappability the rule protects. The rule still binds collaborators that lack such a seam: third-party clients (`Stripe::Client`, an HTTP or S3 SDK) and this repo's own service objects — inject those.

## Testing

- Every module of behaviour gets a test file, even if it's only a smoke test. A unit needs no test file if it has no behaviour (pure constants, data definitions, types), is a script that doesn't ship, or is a wrapper over stdlib. `Bottrall/RequireTestFile` and `bottrall/require-colocated-test` check that a file defining behaviour has one.
- Only test what can change. Static code — generated files, constants, trivial accessors — gets at most a smoke test. Generated code is pinned at its generator: test the generator, not each generated output.
- A test that pins a why is a last resort, for when a better name and a better design can't make the code obvious. It's for a fact outside the code that a change could break unseen, such as a caller that relies on the behaviour or another tool's quirk, and its name states that fact ("keeps in-flight handlers running after the input ends, because embedders rely on it"). Every other test name states the behaviour only.
- A test file tests only the concerns of the unit it's mapped to. If testing X requires driving Y's entry point, either the behaviour belongs in X's own file with collaborators injected, or Y's file is covering for a missing X test. A behaviour belongs to the unit whose contract it is, even when observing it means calling through an object that unit returns. A composer's tests assert the composer's outcomes only — never a collaborator's branches, which are pinned in the collaborator's own file.
- Order tests the way the code is ordered: `describe` blocks follow the order of the methods in the source. `Bottrall/TestOrder` and `bottrall/test-order` check this. Inside one, refusals and early returns come first, in the order the code checks them, then the main path, then whole-result tests. In Ruby, `bin/ci` prints the order a `describe`'s tests should follow, by how far into its method each one runs, when they differ. Put a new test where its branch sits, not at the end.
- Test every branch: every early return, conditional, and error path gets a test. A branch no input can reach is dead: delete it.
- Branch coverage is gated at 100%, with no exclusions: no `:nocov:`, `simplecov:disable` or `v8 ignore`, and no file left out of coverage.
- A test must fail when you delete the branch it covers: build the input so every earlier guard passes, and give each operand of `a && b` a test where it alone decides.
- When you move behaviour into a new unit, move its tests in the same commit; the old caller keeps one test showing it's wired up.
- One assertion per test: each `it` makes exactly one `assert_*` or `expect`. A test that wants two is two tests.
- In Ruby, to check an error's message, use `assert_raises_with_message`; capturing the error and asserting on it is two assertions.
- Never mock code you own. Don't patch a module, method or import to change what it does (`vi.mock`, `vi.spyOn`, `Minitest::Mock`, `stub`); pass the unit a fake through the parameters it already takes its collaborators by.

## Ruby typing

- Steep runs `D::Ruby.all_error`: every diagnostic is an error, in every file. Fix the annotation or the code; never loosen a diagnostic or `ignore` a path in the Steepfile, and never write `steep:ignore`. A missing stdlib or gem signature goes in `sig/_private`, or in `sig/manual` when a shipped signature names it.
- Annotate every method in `lib/` with rbs-inline doc style: one `# @rbs name: Type` per param plus `# @rbs return: Type`, never the one-line method-type or `#:` method form. The exceptions take the whole-method form: a generic method (`# @rbs [T] (T value) -> Array[T]`), which the per-parameter tags can't express, an overloaded method (`# @rbs () { (R) -> void } -> self | () -> Enumerator[R, self]`), whose signatures the tags can't keep apart, and a method with a parameter whose name starts with `_` (`# @rbs (String _prompt) -> void`), since rbs-inline ignores a `# @rbs _prompt:` tag and leaves the parameter untyped. Constants and `attr_reader`s rbs-inline can't infer take a trailing `#: Type` on the same line; one on the line above is ignored. Don't name a parameter `as`, `in`, `out`, `return`, `self`, `unchecked` or `yields`: rbs-inline reads those words in a `# @rbs` tag as RBS keywords and types the parameter `untyped`, and `bin/typecheck` fails when a tagged parameter comes out `untyped`. `Bottrall/RbsInlineForm` checks the form.
- An `attr_reader`/`attr_writer`, or an `alias`, needs a `# @dynamic name` line directly above it, or Steep reports `MethodDefinitionMissing`.
- Declare an interface only when different objects satisfy it — two or more implementers, or a contract a consumer implements — or when a boundary forbids naming the one class. When only one class is ever passed, annotate that class; a test fake is not a second implementer. In Ruby, the "smallest interface" from code-style is the concrete class until this two-implementer test passes.
- A record that other code only reads, compares or destructures is a `Data.define` of typed fields, and nothing else; `Bottrall/DataDefine` checks the shape, and `bin/typecheck` fails when `sig/` declares the record's class again. Anything that needs a method, a default or a changing field, or that other code calls to do work, is a plain class: frozen when nothing changes, with typed readers and a typed `initialize`. Never `Struct`. A `Data` record is never a namespace: put a record and the records it holds under a module, each a bare constant in its body (`module Shop::Orders; Order = Data.define(...); Line = Data.define(...); end`), never `Order::Line` under the `Order` record. A record keeps its own file when its owner has no methods to hold it.
- `sig/generated/` is written by `bin/generate` from the inline annotations: never hand-edit it, and commit it with the `lib/` change that moved it.
- `sig/manual/` mirrors `lib/` for hand-written signatures rbs-inline can't generate: interfaces, the `extend self` re-declaration every `extend self` module needs (rbs-inline drops `extend self`), and a constant assigned under its namespace without reopening it, such as `version.rb`'s `Riffer::Rig::VERSION = '0.1.0'` (`VERSION: String` inside `module Riffer::Rig`, or `class` for a class namespace), which rbs-inline skips. A type alias may instead be declared inline with `# @rbs!` beside the code that uses it. It also declares any stdlib or other gem's type that a signature in `sig/generated` or `sig/manual` names and the stdlib and collection signatures don't declare under that name, since a project that installs the gem loads `sig/manual` but not `sig/_private`: an interface of the methods used, or an empty module when the signature `extend`s or `include`s that module, in the file of the namespace whose code uses it. `bin/typecheck` fails when a shipped signature names a type only `sig/_private` declares.
- `sig/_private/` holds stubs for the other gaps in stdlib and third-party signatures, the ones only method bodies use, one file per gem or library (`open3.rbs`). Check the gem's own RBS and gem_rbs_collection before writing one, and delete the stub once real signatures exist. RBS skips `_`-prefixed directories in library mode, so the stubs never reach projects that install this one.

## Comments and documentation

No comments (`Bottrall/NoComments`, `bottrall/no-comments`) except machine annotations and license notices. Code should be obvious on its own. When it isn't, fix the code: first a better name, so it says what a thing is or does; then a better design, because code that needs explaining is often a design smell, such as a fact kept in two places, a hidden dependency, or a function doing two things. Only when neither can carry it is a why pinned in a test (see testing.md).

Documentation lives in the guides, not in comments. What a signature can't express — what a method raises, ordering guarantees, what an implementer must honour — is documented there.

## Making a change

These are mistakes no check can decide. Read them before you write and again before you hand back.

Before writing:

- Before adding a constant, regex, formula or helper, grep for one that already exists and call it, making it public if you must, rather than writing a second copy that can drift.
- Before writing a loop, format string or helper over a core type or a gem's objects, check that type's methods and use the built-in when one does the job.
- Before adding a new type, entry kind or file, check whether an existing one can carry the change. Write only what this change uses: a hook, ignore or config entry for something that doesn't exist yet belongs to the change that adds it.

While writing:

- When you branch on a value a library defines (an RBS type, a parser node, a Rack callable), list every variant, including wrappers, aliases and bare generics, and handle each one or send it to the documented "unsupported" result.
- A method that promises a domain error or result converts only the failures it expects into that result, by naming their classes. Anything unexpected propagates: never `rescue StandardError` or a bare `rescue` to keep a contract. Code in `rescue` and `ensure` must not raise. A loop that must survive a user's edit (a dev server, a watcher) rescues only the errors that edit can cause, reports them, and lets anything else crash.
- A size limit on input doesn't limit the work. For each parser of untrusted input, name what grows with it (error count, copied strings, digits, retries) and cap each one before doing the work.
- When one side writes a value and another reads it back, test the awkward values round-trip, and run any generator or diff twice to show the second run changes nothing.
- Don't add a fallback (`|| {}`, `&.`, a default) for a case no real input reaches; use `fetch` so a broken assumption fails loudly.

After a change:

- When behaviour changes, find every sentence in the README and guides about it and make each one match what the code checks.
- Docs describe the code as it is. What changed, since which version and how to upgrade go in the PR title and body, which become the changelog, never in a README, guide or comment. A breaking change gets a `!` in its title and a `BREAKING CHANGE:` footer saying what users must do.
- When a review finds a bug, fix its class: search the diff for the same shape and test each instance.
- A follow-up you mention in a PR body is an issue you file before merging.
