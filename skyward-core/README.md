# Skyward Core

> [!CAUTION]
> Skyward is pre-1.0. Everything this README describes is built, as [Status](#status) lists, but parts of the [Skyward API](../skyward-api/README.md#status) and [Skyward ORM](../skyward-orm/README.md#status) specs aren't yet. Any release may change the API, so don't run it in production yet.

The plumbing that [Skyward API](../skyward-api/README.md) and [Skyward ORM](../skyward-orm/README.md) share. You don't add it to your Gemfile: each of them depends on it, at exactly the same version.

## What it owns

- **The `Skyward` namespace.** Skyward Core opens it, and every Skyward gem's Zeitwerk loader extends it. Each gem's names live in that gem's own namespace there: `Skyward::Core`, `Skyward::API` and `Skyward::ORM`.
- **The `skyward` command.** It comes with Skyward Core, so it's there whichever Skyward gems you install. Each gem adds its own commands to it.
- **Loading RBS signatures.** One loader finds your app's signatures and those of the gems it uses, for every Skyward gem. It reads them when your app boots, every boot, from the `sig/` you deployed, and loads each signatures directory once, for Skyward API and Skyward ORM to share. So `rbs` is a runtime dependency and your app ships its `sig/`: production doesn't boot from types compiled at deploy time. A process pays for the load once, or a forking server once for all its workers when you [preload the signatures](#preloading-in-a-forking-server), and what boots is what you deployed.
- **Keeping `sig/generated` current.** One function regenerates your app's `sig/generated` from its Ruby with rbs-inline, and the Skyward commands that read types call it first, so you never run rbs-inline by hand. `skyward check` only checks it's current, for CI.
- **Reading RBS types.** One reader turns a signature into values that Skyward API and Skyward ORM each build their own mappings on, so a `Todo` read from the database and a `Todo` sent as JSON are the same thing.
- **`Skyward::Core::BootError`**, which every Skyward gem raises when your app can't boot, saying why.
- **Pointing a boot error at its source.** A boot error about your Ruby or RBS shows an excerpt of the file, with a `path:line` header and carets under the problem, and a "Did you mean" suggestion for a misspelt name, rendered the same way by every Skyward gem.

## Adding commands

The `skyward` executable finds each installed gem's `lib/skyward/<gem>/commands.rb` with `Gem.find_files` and loads it, and that file registers the gem's commands:

```ruby
Skyward::Core::CLI.register('routes', 'List every route and the method that serves it') do |args|
  # ...
end
```

`skyward` with no command, `skyward help`, `--help` or `-h` lists every registered command with its description. An unknown command prints the same list and exits with status 1. A command fails by exiting (`abort "why"`); one that returns has succeeded.

## Preloading in a forking server

A server that forks its workers can load the signatures once, before it forks, for every worker to share. Load them in a file the server runs before it forks:

```ruby
# preload.rb
require 'skyward/api'
require 'skyward/orm'

SIGNATURES = Skyward::Core::Signatures.load('sig') #: RBS::DefinitionBuilder
```

With Falcon, that's `falcon serve --preload preload.rb`, or `preload 'preload.rb'` in `falcon.rb`. Each worker then boots your app as it would without it, and its `Skyward.connect` and `Skyward.app` find the signatures loaded.

- **Keep what `load` returns.** The loader holds it only weakly, so without the constant it can be collected before the fork, and each worker loads the signatures again.
- **Require every Skyward gem your app uses first.** Each one registers its own `sig/` when it's required, and one that registers after the load makes each worker load the signatures again.
- **Load the directory your app does.** That's `sig`, unless you pass `signatures:` to `Skyward.connect` or `Skyward.app`.
- **Call `Skyward.connect` after the fork, in each worker.** It opens a connection, and processes can't share one. `Skyward.app` opens none, so you can also load your app's classes and build it before the fork, for the workers to share that too, as long as nothing the file requires calls `Skyward.connect`.

Each worker still reads every `.rbs` file to check that the signatures haven't changed.

## Ruby

Skyward supports every Ruby that isn't end-of-life (3.3 and later, as of November 2026).

## Status

This README is the spec, and this section lists each part of it that's built, as it lands. The gem opens the `Skyward` namespace and sets up its loader.

- **The `skyward` command.** The executable loads each installed gem's `commands.rb`, `Skyward::Core::CLI.register` adds a command, and `skyward` lists them and runs one, as [Adding commands](#adding-commands) describes. For the commands to run other gems' executables, `Skyward::Core::CLI::Executable.find(name, feature: name)` returns the path of gem `name`'s executable `name` when `feature` can be required in the bundle `skyward` runs in, or `nil` otherwise, and `Skyward::Core::CLI::Executable::CAPTURE` runs a command with an environment in a directory and returns its output, errors included, and whether it succeeded.
- **Loading RBS signatures.** `Skyward::Core::Signatures.load(directory)` returns an `RBS::DefinitionBuilder` over every `.rbs` file under `directory`, the `sig/` of each Skyward gem that has registered it with `Skyward::Core::Signatures.register(path)`, and the `date`, `time` and `bigdecimal` libraries. Skyward Core registers its own. A load of signatures that haven't changed, the same directory however it's spelled, the same registered gems' `sig/` and every `.rbs` file under them with the same path and contents, returns the builder still in use, so Skyward API and Skyward ORM share one environment. Anything else loads them again. The loader keeps only the builder it last returned, and weakly, so it's shared while a reader uses it and collected once none does, and then loads again. A process forked while the builder is held shares it, as [Preloading in a forking server](#preloading-in-a-forking-server) describes. A directory that doesn't exist contributes nothing. A file that doesn't parse, a name declared twice, or a class whose declarations disagree on its type parameters raises `Skyward::Core::BootError` with an excerpt: carets under the token that doesn't parse (`Syntax error: <RBS's message>.`), under each declaration's name (`Todo is declared twice.`), or under the name of the declaration RBS names. A load that fails keeps nothing, so every load raises it until the signatures change.
- **Keeping `sig/generated` current.** `Skyward::Core::Signatures::Inline.generate(directory, rbs_inline:, capture:)` runs the rbs-inline executable at `rbs_inline` through `capture`, in `directory` and in its default opt-in mode, which reads only files marked `# rbs_inline: enabled`, over every `.rb` file there outside `test/`, `spec/`, `vendor/`, `tmp/` and hidden directories, into a scratch directory, as `skyward check` does. It then writes each file whose content differs to `directory`'s `sig/generated`, leaving the others untouched, removes each file there that rbs-inline no longer generates, and any directory that leaves empty, and returns `nil`. When rbs-inline fails, it changes nothing and returns a message with rbs-inline's output, for the command to report. With no `rbs_inline`, as in a bundle without rbs-inline, it runs nothing and returns `nil`, so the app runs with `sig/generated` as committed.
- **Reading RBS types.** `Skyward::Core::Types::Reader.new(builder, refinements: {})` takes the `RBS::DefinitionBuilder` that `Skyward::Core::Signatures.load` returns, and `read(type)` turns an RBS type into a frozen `Data` value from `Skyward::Core::Types`: a `Scalar` (`:integer`, `:float`, `:string`, `:bool`, `:date`, `:time`, `:decimal` (a `BigDecimal`) or `:untyped`), a `Literal` (a String, Integer, boolean or `nil`), an `Enum` of Symbols, a `Nullable`, an `ArrayOf`, a `HashOf` (a `Hash[String, T]`, of its values' type), a `Record` or `Named` class with `Field`s (a name, a type and whether it's required), a `Union`, or a `Refined`. It expands aliases, generic ones included, reads `T?` and `T | nil` as `Nullable` and a union of symbol literals as one `Enum`, and flattens nested unions, dropping duplicates. `refinements:` maps an alias's full name (`"::Skyward::ORM::uuid"`) to a Symbol (`:uuid`), so a gem can tell which alias a type was written with: an alias in it reads as a `Refined` of what the alias expands to (`type`) and that Symbol (`as`), wherever it's reached, directly, through another alias of it, or inside a `T?` (a `Nullable` of the `Refined`), an `Array[T]` or a record. Every other alias, and every alias when `refinements:` is left out, expands to what it names and keeps nothing of it. A class is `Named` when its RBS declares public instance `attr_reader`s, rbs-inline's `Data.define` output included: its fields come from its own declarations, in written order, across every file that reopens it, skipping `private` sections. A type it can't read, such as an interface, a tuple, a proc, a `Hash` whose keys aren't `String`s or a class with no readers, comes back as an `Unreadable` naming the type, the class and reader it was found at (`Todo#tags`), what to use instead, and its `suggestion`: for a class name no loaded signature declares (`attr_reader list: Lisst`), the closest declared class name, and otherwise `nil`, for the caller to raise `Skyward::Core::BootError` with its own context. A class with no loaded Ruby class raises `Skyward::Core::BootError` with an excerpt of its declaration, carets under its name, and a type that refers to itself raises it naming the cycle. `type_name(klass)` finds a Ruby class's RBS declaration (none for an anonymous class), and `method_type(type_name, method)` a method's signature, raising `Skyward::Core::BootError` when RBS can't build the class. When RBS's error has a location, the message is RBS's without it, plus an excerpt, and a type name RBS can't find adds `Did you mean ...?` with the closest declared name of the same kind.
- **`Skyward::Core::BootError`**, for any Skyward gem to raise when an app can't boot.
- **Pointing a boot error at its source.** A `Skyward::Core::Diagnostics::Spot` is a file, a line, that line's text, and optionally a range of character columns to put carets under. `Skyward::Core::Diagnostics::Spots.rbs(location)` makes one from an `RBS::Location`, from the buffer RBS keeps in memory. The rest read a Ruby file through Prism, and return `nil` when it can't be read or nothing on the line matches, as when it changed after it loaded. Given a `Method`, `keyword_parameter(method, name)`, `parameters(method)` and `method_name(method)` find its `def` and return a spot under one keyword parameter, the whole parameter list, or its name. Given a file and line, as from `caller_locations`, `keyword_key(path, line, call:, key:)` and `keyword_value(path, line, call:, key:)` find the call named `call` that starts there and return a spot under a keyword argument's key (`lsit_id:`) or value (`:show`), `symbol(path, line, call:, value:)` under a Symbol argument, and `string(path, line, call:, part:)` under a part of a String argument (`:id` in `"/:id"`). `reader_type(path, line)` returns a spot under the type in an `attr_reader`'s `#:` comment. `Skyward::Core::Diagnostics::Excerpt.render(spots)` renders spots, in order, as a block indented four spaces for a message to include, or `nil` with no spot. Each file's spots make a block starting with a `path:line` header naming the first line that has carets, else the first line, with the path relative to the current directory when it's inside it. Its lines follow in line order, with their common leading whitespace removed, `...` between two lines that aren't adjacent, and a line of `^` under each spot's columns. `Skyward::Core::Diagnostics::Suggestion.closest(name, names)` returns the closest of `names` to `name` from Ruby's `DidYouMean::SpellChecker`, or `nil` when none is close, and requires `did_you_mean` itself, so it works under `--disable-did_you_mean`.
