# Skyward ORM

> [!CAUTION]
> Skyward ORM is pre-1.0. Any release may change the API, so don't run it in production yet.

A Ruby ORM for PostgreSQL and SQLite where **a class is a table and its rows are values**.

You write a plain Ruby class with a typed reader for each column, and tell Skyward ORM which table it lives in. From then on the class is the table: you query it and write to it, and Skyward ORM writes its migrations from it. Rows come back as frozen instances of your class.

It's half of Skyward. The other half is [Skyward API](../skyward-api/README.md), and you can use either without the other.

```ruby
# rbs_inline: enabled
require 'skyward/orm'

class Todo < Skyward::ORM::Record
  table :todos
  default done: false

  # @dynamic id, title, done
  attr_reader :id     #: Integer
  attr_reader :title  #: String
  attr_reader :done   #: bool
end

Skyward.connect('sqlite://todos.db')

Todo.into(Todo).insert(title: 'Buy milk')
# => #<Todo id=1, title="Buy milk", done=false>

Todo.where(done: false).map(&:title)
# => ["Buy milk"]

Todo.where(id: 1).update(done: true)
# => 1
```

```sh
$ skyward migration create_todos   # writes the CREATE TABLE for you, from the class
$ skyward migrate
```

---

## Contents

- [Install](#install)
- [Tables](#tables)
- [Migrations](#migrations)
- [Connecting](#connecting)
- [Reading](#reading)
- [Projections, joins and aggregates](#projections-joins-and-aggregates)
- [Raw SQL](#raw-sql)
- [Writing](#writing)
- [Transactions](#transactions)
- [Types](#types)
- [Testing](#testing)
- [CLI](#cli)

---

## Install

```ruby
# Gemfile
gem 'skyward-orm'
gem 'pg'       # or 'sqlite3'
```

Skyward ORM supports every Ruby that isn't end-of-life (3.3 and later, as of November 2026), and PostgreSQL and SQLite 3.35 or later. On PostgreSQL it needs the pg gem 1.6 or later, built against libpq 17 or later, as its precompiled gems are.

---

## Tables

A table is a Ruby class that subclasses `Skyward::ORM::Record`. Each `attr_reader` is a column, and its `#:` comment is the column's type.

```ruby
# rbs_inline: enabled

class Todo < Skyward::ORM::Record
  table :todos
  references :list_id, List, on_delete: :cascade
  default priority: :normal, done: false, created_at: Skyward.sql('now()')
  check :title, length: 1..200
  index :list_id, :done

  # @dynamic id, list_id, title, priority, due_on, done, created_at
  attr_reader :id          #: Integer
  attr_reader :list_id     #: Integer
  attr_reader :title       #: String
  attr_reader :priority    #: :low | :normal | :high
  attr_reader :due_on      #: Date?
  attr_reader :done        #: bool
  attr_reader :created_at  #: Time

  # @rbs today: Date
  # @rbs return: bool
  def overdue?(today = Date.today) = !done && !due_on.nil? && due_on < today
end
```

Everything at class level describes or queries `todos`, and an instance is a row. A row is frozen, compares with `==`, and has `to_h`, `with` and pattern matching. You can build one yourself with `Todo.new(id: 1, title: "Milk", ...)`, giving every column.

The `# @dynamic` line lists the columns for Steep, which doesn't count an `attr_reader` as defining a method.

The class body is the schema:

| Declaration                              | Means                                                         |
| ---------------------------------------- | ------------------------------------------------------------- |
| `table :todos`                           | the rows live in `todos`                                      |
| `primary_key :uuid`                      | the primary key, if it isn't `:id`                            |
| `references :list_id, List`              | a foreign key to `List`'s primary key (`on_delete:` optional) |
| `default done: false`                    | column defaults; `Skyward.sql('...')` for an SQL expression    |
| `unique :email`                          | a unique constraint, on one or more columns                   |
| `check :title, length: 1..200`           | a check constraint on the column's length; `check :title, Skyward.sql('...')` for any other SQL expression |
| `index :list_id, :done`                  | an index, on one or more columns                              |

`on_delete:` is `:cascade`, `:restrict`, `:set_null`, `:set_default` or `:no_action`.

Column types come from the `#:` comments. `T?` means a nullable column, everything else is `NOT NULL`, and a union of symbols such as `:low | :normal | :high`, or of strings such as `"low" | "normal" | "high"`, gets a check constraint for its values. [How types map](#how-types-map) lists them all.

For a `uuid` column, one of raw bytes, or a narrower integer, use the aliases `uuid`, `bytes`, `int32` and `int16`:

```ruby
# rbs_inline: enabled
# @rbs use Skyward::ORM::*

class User < Skyward::ORM::Record
  table :users
  default id: Skyward.sql('gen_random_uuid()')

  # @dynamic id, logins, invited_by, avatar
  attr_reader :id          #: uuid
  attr_reader :logins      #: int32
  attr_reader :invited_by  #: uuid?
  attr_reader :avatar      #: bytes?
end
```

---

## Migrations

You don't write migrations by hand. Change the class, and Skyward ORM writes the SQL that changes the database to match:

```
$ skyward migration create_todos
Todo has no table yet:
  + todos  7 columns, 1 reference, 2 checks, 1 index
Wrote db/migrate/20261018093000_create_todos.sql. Review it, then run `skyward migrate`.
```

```sql
-- db/migrate/20261018093000_create_todos.sql
CREATE TABLE todos (
  id          bigint GENERATED ALWAYS AS IDENTITY CONSTRAINT todos_pkey PRIMARY KEY,
  list_id     bigint      NOT NULL CONSTRAINT todos_list_id_fkey REFERENCES lists ON DELETE CASCADE,
  title       text        NOT NULL CONSTRAINT todos_title_check CHECK (length(title) BETWEEN 1 AND 200),
  priority    text        NOT NULL DEFAULT 'normal' CONSTRAINT todos_priority_check CHECK (priority IN ('low', 'normal', 'high')),
  due_on      date,
  done        boolean     NOT NULL DEFAULT false,
  created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX todos_list_id_done_index ON todos (list_id, done);

-- down
DROP TABLE todos;
```

Later, add `:notes #: String?` to `Todo` and run it again:

```
$ skyward migration add_notes_to_todos
Todo differs from the todos table:
  + notes  text NULL
Wrote db/migrate/20261019141500_add_notes_to_todos.sql. Review it, then run `skyward migrate`.
```

```sql
-- db/migrate/20261019141500_add_notes_to_todos.sql
ALTER TABLE todos ADD COLUMN notes text;

-- down
ALTER TABLE todos DROP COLUMN notes;
```

Any other change to the class works the same way. Rename `notes` to `details`, make `due_on` a `Date`, and add `index :due_on`:

```
$ skyward migration rework_todos
Did you rename todos.notes to todos.details? [y/N] y
Todo differs from the todos table:
  ~ details             renamed from notes
  ~ due_on              NOT NULL, was NULL
  + todos_due_on_index  index (due_on)
Wrote db/migrate/20261020110000_rework_todos.sql. Review it, then run `skyward migrate`.
```

```sql
-- db/migrate/20261020110000_rework_todos.sql
ALTER TABLE todos RENAME COLUMN notes TO details;
-- TODO: backfill the NULLs in todos.due_on before it becomes NOT NULL
ALTER TABLE todos ALTER COLUMN due_on SET NOT NULL;
CREATE INDEX todos_due_on_index ON todos (due_on);

-- down
DROP INDEX todos_due_on_index;
ALTER TABLE todos ALTER COLUMN due_on DROP NOT NULL;
ALTER TABLE todos RENAME COLUMN details TO notes;
```

The summary marks what's added `+`, dropped `-` and changed `~`: columns, their types, `NULL`s and defaults, and indexes, uniques, checks and references.

- **Migrations are plain SQL files you commit.** Read them, edit them, and add data backfills to the same file. Each runs once, in order, inside a transaction, and `skyward rollback` runs the `-- down` section. Don't edit the up section of one that has run: `skyward migrate` raises `Skyward::ORM::MigrationError`.
- **A `-- TODO` marks what needs you:** a column with no type, a new required column with no default for the rows already there, or a column made required whose `NULL`s need filling.
- **Skyward ORM asks before it renames.** If a column disappears and another of a compatible type appears, it asks whether you renamed it, so run `skyward migration` in a terminal. No drops one and adds the other.
- **Every constraint and index is named** after its table, columns and kind, such as `todos_title_check`.
- **Write your own with `skyward migration --empty backfill_priorities`**, for a backfill, or for what a class can't declare, such as an index on an expression, one with a `WHERE`, or a generated column. `skyward migration` leaves those as they are.
- **A generated column** needs its own migration first. Then give it an `attr_reader` and a type like any other column, and read it as usual.

Business rules like the title length live in the database, where they hold for every writer, and they come back to Ruby as a [`Violation`](#when-the-database-says-no).

---

## Connecting

```ruby
Skyward.connect(ENV.fetch('DATABASE_URL'), pool: 10)
```

Call it once, where your app boots. Every query then uses that database. The URL is `postgres://...`, `sqlite://path/to/file.db` or `sqlite://:memory:`.

| Option                 | Default | What it does                                                                                                                              |
| ---------------------- | ------- | ----------------------------------------------------------------------------------------------------------------------------------------- |
| `pool:`                | `5`     | How many connections it opens at most. A query that waits 5 seconds for one raises `Skyward::ORM::PoolTimeout`.                            |
| `signatures:`          | `'sig'` | The directory your `.rbs` files are in.                                                                                                   |
| `check:`               | `true`  | Compares your table classes with the database, below.                                                                                     |
| `default:`             | `true`  | Makes it the database every query uses. See [A second database](#a-second-database).                                                      |
| `instrument:`          | `nil`   | A hook around every statement. See [Instrumenting](#instrumenting).                                                                       |
| `prepared_statements:` | `true`  | Keeps prepared statements on each connection. Pass `false` behind PgBouncer before 1.22 in transaction pooling mode.                       |

When you connect, Skyward ORM compares every loaded table class with the database and refuses to start if a table, a column, its type or its nullability doesn't match:

```
Skyward::ORM::SchemaMismatch: Todo doesn't match the todos table

  notes  todos has no column notes.
         Run `skyward migrate`, or `skyward migration` if you haven't generated one.
```

The migration commands skip the check, so the `Skyward.connect(url)` in your `boot.rb` needs no change.

### A second database

A read replica, or a second primary, is another `Skyward.connect`, with `default: false` so it doesn't replace the database every query uses. It returns the database, which you keep in a constant or inject into what needs it:

```ruby
Skyward.connect(ENV.fetch('DATABASE_URL'), pool: 10)
REPLICA = Skyward.connect(ENV.fetch('REPLICA_URL'), pool: 10, default: false) #: Skyward::ORM::Database

Skyward.using(REPLICA) { Todo.where(done: false).to_a }
```

`Skyward.using` makes the database current for its block, for the current fiber and the fibers and threads it starts there. A query runs on the database that's current when it runs, so return rows (`to_a`) from the block, not a query.

### Instrumenting

`instrument:` takes a hook that Skyward ORM calls around every statement it sends, so you can log the SQL while you debug, or put an APM span around it:

```ruby
log_sql = lambda do |execution, &run|
  ms = run.call
  LOGGER.debug(format('%.1fms  %s', ms, execution.sql))
end

Skyward.connect(ENV.fetch('DATABASE_URL'), instrument: log_sql)
```

```ruby
trace_sql = lambda do |execution, &run|
  attributes = { 'db.system.name' => execution.adapter.to_s, 'db.query.text' => execution.sql }
  TRACER.in_span('sql', kind: :client, attributes:) { run.call }
end
```

The hook is anything that responds to `call(execution) { ... }`. It must call its block exactly once, which runs the statement and returns how long it took in milliseconds. If the statement fails, the block raises the driver's exception.

The execution is a `Skyward::ORM::Execution`, with the `sql` as sent, its `binds`, and the `adapter`, `:postgresql` or `:sqlite`.

**`binds` hold your users' data**, such as their emails and names, and so can the message of the driver's exception. Log them only while you debug, on your own machine.

---

## Reading

Every query starts at the table. Queries are immutable: each method returns a new query, and nothing runs until you ask for rows.

```ruby
open = Todo.where(done: false).order(created_at: :desc)

open.limit(20).to_a       # => Array[Todo]
open.first                # => Todo or nil
open.count                # => Integer, via COUNT(*)
open.exists?              # => bool
Todo.find_by(id: 42)      # => Todo or nil
Todo.all                  # => every row, as a query
```

Queries are `Enumerable`, so `each`, `map`, `group_by` and friends work. `where` filters in SQL. `select` and `filter` filter in Ruby after fetching.

| Ruby                                     | SQL                                                           |
| ---------------------------------------- | ------------------------------------------------------------- |
| `where(done: false)`                     | `done = false`                                                |
| `where(due_on: nil)`                     | `due_on IS NULL`                                              |
| `where(priority: [:high, :normal])`      | `priority IN ('high', 'normal')`                              |
| `where(due_on: ..Date.today)`            | `due_on <= '2026-10-18'`                                      |
| `where(due_on: Date.today...)`           | `due_on >= '2026-10-18'`                                      |
| `where(created_at: from...to)`           | `created_at >= ? AND created_at < ?`                          |
| `exclude(done: true)`                    | `NOT (done = true)`                                           |
| `where(done: false).or(priority: :high)` | `done = false OR priority = 'high'`                           |
| `where("title ILIKE ?", "%milk%")`       | `(title ILIKE '%milk%')`, with the value bound as a parameter |

- A column the class doesn't have, or a value its column's type doesn't take, raises an `ArgumentError` as the query is built.
- `exclude` keeps the rows where a nullable column is `NULL`: `exclude(due_on: Date.today)` includes todos with no `due_on`.
- `or` joins to everything before it: `where(a).where(b).or(c)` is `(a AND b) OR c`.
- Match the contents of a `Hash[String, untyped]` or an `Array[T]` column with an SQL string, such as `where("? = ANY(tags)", "milk")` on PostgreSQL, or `where("EXISTS (SELECT 1 FROM json_each(tags) WHERE value = ?)", "milk")` on SQLite.

Order and paging: `order(:title)`, `order(created_at: :desc)`, `limit(20)` and `offset(40)`.

### Scopes are class methods

```ruby
# @rbs use Skyward::ORM::*

class Todo
  # @rbs return: Query[Todo]
  def self.open = where(done: false).order(created_at: :desc)

  # @rbs today: Date
  # @rbs return: Query[Todo]
  def self.overdue(today: Date.today) = open.where(due_on: ...today)
end

Todo.overdue.to_a
Todo.open.where(list_id: 3)                # start from a scope, then narrow it
Todo.where(list_id: 3).merge(Todo.open)    # or combine two queries with merge
```

A file that names Skyward ORM's types in its signatures starts with `# @rbs use Skyward::ORM::*`, so they can write `Query[Todo]` for `Skyward::ORM::Query[Todo]`.

`merge` adds another query's clauses to this one, as if each had been called after its own. The other query's `limit` and `offset` replace this one's.

### Seeing the SQL

Every query can show its SQL without running it:

```ruby
sql, binds = Todo.where(done: false, priority: [:high, :normal]).order(created_at: :desc).to_sql

puts sql
# SELECT "id", "list_id", "title", "priority", "due_on", "done", "created_at" FROM "todos"
# WHERE "done" = $1 AND "priority" IN ($2, $3) ORDER BY "created_at" DESC

binds # => [false, "high", "normal"]
```

### Related rows

Load related rows with a second query, and group them:

```ruby
lists = List.order(:name).to_a
todos = Todo.where(list_id: lists.map(&:id)).group_by(&:list_id)

lists.map { |list| ListWithTodos.new(**list.to_h, todos: todos.fetch(list.id, [])) }
```

---

## Projections, joins and aggregates

When you want a different shape, describe it with any class that takes keyword arguments (`Data` is the easiest) and select `into` it:

```ruby
TodoTitle = Data.define(:id, :title)

Todo.where(done: false).into(TodoTitle).to_a
# SELECT id, title FROM todos WHERE done = false
# => Array[TodoTitle]
```

A member reads the column with the same name. Anything else takes an SQL expression:

```ruby
TodoWithList = Data.define(:id, :title, :list_name)

Todo.join(List, list_id: :id).into(TodoWithList, list_name: 'lists.name')
# SELECT todos.id, todos.title, lists.name AS list_name
# FROM todos JOIN lists ON todos.list_id = lists.id

OpenCount = Data.define(:list_id, :open)

Todo.where(done: false).group(:list_id).into(OpenCount, open: 'count(*)')
# SELECT list_id, count(*) AS open FROM todos WHERE done = false GROUP BY list_id
```

An expression is raw SQL that goes into the query exactly as written: never build one from user input. Pass user input to `where`, which binds it as a parameter.

`join` is an inner join and `left_join` is a left join. A joined table's columns always need an expression.

---

## Raw SQL

When a query is easier to write than to build, write it, and name the shape you want back:

```ruby
Overdue = Data.define(:title, :days_late)

Skyward.query(Overdue, <<~SQL, Date.today)
  SELECT title, current_date - due_on AS days_late
  FROM todos
  WHERE due_on < ? AND NOT done
  ORDER BY days_late DESC
SQL
# => Array[Overdue]
```

Values are always bound as parameters. If you leave out the class, you get an array of symbol-keyed hashes.

---

## Writing

A write returns how many rows it changed, unless you ask for rows with `into`:

```ruby
Todo.insert(title: 'Buy milk', list_id: 1)                                         # => 1
Todo.insert_all([{ title: 'Eggs', list_id: 1 }, { title: 'Bread', list_id: 1 }])   # => Integer, the rows inserted
Todo.where(id: 42).update(done: true)                                              # => Integer, the rows updated
Todo.where(done: true).delete                                                      # => Integer, the rows deleted
```

`into` names the rows to return instead. It can come anywhere before the write, but ahead of any [`on_conflict_do_...`](#when-the-row-already-exists):

```ruby
Id = Data.define(:id)

Todo.into(Todo).insert(title: 'Buy milk', list_id: 1)                                       # => Todo, every column
Todo.into(Id).insert(title: 'Buy milk', list_id: 1)                                         # => Id, RETURNING "id"
Todo.into(Id).insert_all([{ title: 'Eggs', list_id: 1 }, { title: 'Bread', list_id: 1 }])   # => Array[Id], the inserted rows' ids
Todo.where(id: 42).into(Todo).update(done: true)                                            # => Array[Todo], the updated rows
Todo.where(done: true).into(Id).delete                                                      # => Array[Id], the deleted rows' ids
```

- Columns with a default and nullable ones are optional. Leaving out any other raises an `ArgumentError` before any SQL runs, as does a column the class doesn't have, or a value its column's type doesn't take.
- `insert_all` is one `INSERT`, so every row needs the same columns, and a row that breaks a constraint inserts none of them. The rows it returns are in no promised order.
- A column the database generates is never written.

`update` and `delete` change every row the query matches. To change the whole table, say so with `Todo.all`:

```ruby
Todo.where(**filters).delete   # ArgumentError when filters is empty
Todo.all.update(done: false)   # every todo
```

### When the database says no

A duplicate email or a missing parent row is an outcome your code should handle, so the plain write methods return either their count or rows, or a `Skyward::ORM::Violation`:

```ruby
result = User.into(User).insert(email:)
case result
when User then created result
else result.kind == :unique ? conflict('That email is already registered') : unprocessable(result.message)
end
```

Match on the class with `case`/`when`, which Steep can type-check, and on the violation's `kind`.

`Skyward::ORM::Violation` has `kind` (`:unique`, `:foreign_key`, `:not_null` or `:check`), `constraint` (its name, or `nil` when the database doesn't say), `columns` and the database's `message`. Deleting a row that other rows still reference returns a `:foreign_key` violation.

When a violation would mean a bug, use the bang version: `insert!`, `insert_all!`, `update!` or `delete!`. It returns the same count or rows, or raises `Skyward::ORM::ViolationError`, which carries the violation:

```ruby
Todo.into(Todo).insert!(title: 'Buy milk', list_id: 1)   # => Todo
Todo.where(id: 42).update!(done: true)                   # => Integer
Todo.where(done: true).into(Id).delete!                  # => Array[Id]
```

### When the row already exists

`on_conflict_do_nothing` and `on_conflict_do_update` say what an `insert` or `insert_all` does when its row already exists:

```ruby
# INSERT INTO follows (...) VALUES (...) ON CONFLICT DO NOTHING
Follow.on_conflict_do_nothing.insert(follower_id: 1, followed_id: 2)                      # => 1, or 0 if it was there

# INSERT INTO users (...) VALUES (...) ON CONFLICT (email) DO UPDATE SET name = excluded.name
User.on_conflict_do_update(:email, set: %i[name]).insert(email:, name:)                   # => 1, inserted or updated
```

`on_conflict_do_nothing` leaves the existing row as it was. Given columns, such as `on_conflict_do_nothing(:email)`, it does so only for a conflict on them. Given none, it covers every unique constraint.

`on_conflict_do_update` takes the columns that conflict, which must be the primary key's or a unique constraint's, and in `set:` the ones to change on the existing row, each to the value the insert gave it. The insert must still be a whole row.

With `into`, `on_conflict_do_nothing` returns only the rows it inserted, so `insert` returns `nil` when the row was already there. `on_conflict_do_update` returns the row either way, so setting a column that conflicts to itself finds or creates one:

```ruby
Follow.into(Id).on_conflict_do_nothing.insert(follower_id: 1, followed_id: 2)             # => Id, or nil if it was there
Tag.into(Tag).on_conflict_do_update(:name, set: %i[name]).insert!(name: 'ruby')           # => Tag, new or not
Tag.into(Id).on_conflict_do_nothing.insert_all([{ name: 'ruby' }, { name: 'sql' }])       # => Array[Id], the new tags' ids
```

---

## Transactions

```ruby
Skyward.transaction do
  list = List.into(List).insert!(name: 'Groceries')
  Todo.insert!(title: 'Milk', list_id: list.id)
end
```

Every query inside the block runs in the transaction, and the block's value is returned. It rolls back if the block raises, **or if it returns a `Skyward::ORM::Violation`**, so the non-bang methods compose:

```ruby
result = Skyward.transaction do
  user = User.into(User).insert(email:)
  case user
  when User then Membership.insert(user_id: user.id, team_id:)
  else user # a violation: rolls back, then returns it
  end
end
```

- A `Skyward.transaction` inside another is a savepoint, which rolls back only its own writes.
- A transaction belongs to the fiber that opened it. A fiber or thread started in the block that queries raises `FiberError`, so return its result to the block, or let it start its own transaction.
- Each database has its own transactions, so a `Skyward.using(REPLICA)` block's queries run outside this one.
- `Skyward.transaction?` tells you whether you're inside one.

---

## Types

Skyward ORM reads the same RBS as Steep, whether it's written inline or in `sig/`. With rbs-inline in your bundle, the CLI regenerates `sig/generated` from your inline types, so you never run rbs-inline yourself.

A column without a type still works: its values are whatever the driver returns, and you write its SQL type in the migration yourself.

### How types map

| RBS                                     | PostgreSQL                                | Also compatible on PostgreSQL | SQLite              |
| --------------------------------------- | ----------------------------------------- | ----------------------------- | ------------------- |
| `Integer`                               | `bigint`                                  | `integer`, `smallint`         | `INTEGER`           |
| `int32`                                 | `integer`                                 |                               | `INTEGER`           |
| `int16`                                 | `smallint`                                |                               | `INTEGER`           |
| `Float`                                 | `double precision`                        | `real`                        | `REAL`              |
| `BigDecimal`                            | `numeric`                                 | `numeric(p,s)`                | `TEXT COLLATE decimal` |
| `String`                                | `text`                                    | `varchar`, `uuid`, `citext`   | `TEXT`              |
| `uuid`                                  | `uuid`                                    |                               | `TEXT`              |
| `bytes`                                 | `bytea`                                   |                               | `BLOB`              |
| `bool`                                  | `boolean`                                 |                               | `INTEGER` (0/1)     |
| `Date`                                  | `date`                                    |                               | `TEXT` (ISO 8601)   |
| `Time`                                  | `timestamptz`                             | `timestamp`                   | `TEXT` (ISO 8601)   |
| `:low \| :high`                         | `text` with a check, read back as Symbols | `varchar`                     | `TEXT` with a check |
| `"low" \| "high"`                       | `text` with a check, read back as Strings | `varchar`                     | `TEXT` with a check |
| `T?`                                    | a nullable column                         |                               | a nullable column   |
| `Hash[String, untyped]`                 | `jsonb`                                   | `json`                        | `TEXT` (JSON)       |
| `Array[T]`                              | `T[]`                                     | a compatible `T`, with `[]`   | `TEXT` (JSON)       |

Edit a migration's column to a compatible type and Skyward ORM keeps it. On SQLite, a compatible type is any with the same affinity, such as `varchar(255)` for `TEXT`, or `BOOLEAN`, `DATE` and `DATETIME` for `bool`, `Date` and `Time`.

A `Time` is stored to the microsecond. These types mean the same in Skyward API, so a `Todo` read from the database and a `Todo` sent as JSON are the same thing.

### JSON

A `Hash[String, untyped]` column holds JSON, for settings, metadata or a webhook's payload:

```ruby
# @dynamic settings, payload
attr_reader :settings  #: Hash[String, untyped]
attr_reader :payload   #: Hash[String, untyped]?
```

Its keys are Strings, and its values what JSON holds: `nil`, booleans, Integers, finite Floats, Strings, and Arrays and Hashes of these. Convert anything else, such as a Symbol or a `Time`, before you write it. A row holds the Hash frozen, at every level.

### Decimals

A `BigDecimal` column holds an exact decimal, for a price or a measurement a `Float` would round:

```ruby
# @dynamic price, discount
attr_reader :price     #: BigDecimal
attr_reader :discount  #: BigDecimal?
```

Write it a `BigDecimal` or an Integer, not a `Float`.

SQLite has no exact decimal type, so the column is `TEXT COLLATE decimal`, which compares and orders by value in your own SQL too. Its arithmetic and `sum` return inexact numbers, so sum with `decimal_sum`:

```ruby
Spent = Data.define(
  :shop_id, #: Integer
  :total    #: BigDecimal
)

Product.where(price: 10..).group(:shop_id).into(Spent, total: 'decimal_sum(price)').to_a   # sum(price) on PostgreSQL
```

To compare a computed value, give it the collation back: `HAVING CAST(decimal_sum(price) AS TEXT) COLLATE decimal > ?`.

### Bytes

A `bytes` column holds raw bytes, such as a file, an image or a digest:

```ruby
# @dynamic content, thumbnail
attr_reader :content    #: bytes
attr_reader :thumbnail  #: bytes?
```

A row holds them as a String in binary encoding (`Encoding::BINARY`), so compare it with another String's `.b`. `check :content, length: 1..10_000_000` counts bytes.

A query of the table class reads every column, so keep large files in a table of their own, or leave their column out with `into`. To serve them from Skyward API, send a [Rack triple](../skyward-api/README.md#responses).

In an SQL string or `Skyward.query`, bind bytes as `value.b` on SQLite, and on PostgreSQL write `decode(?, 'hex')` and bind `value.unpack1("H*")`.

### Arrays

An `Array[T]` column holds a list, such as a todo's tags or the weekdays it repeats on, without a join table:

```ruby
# @dynamic tags, reminders, weekdays
attr_reader :tags       #: Array[String]
attr_reader :reminders  #: Array[Time]?
attr_reader :weekdays   #: Array[:mon | :tue | :wed | :thu | :fri]
```

`T` is `Integer`, `Float`, `BigDecimal`, `String`, `bool`, `Date`, `Time` or a union of symbols or of strings. A row holds the Array frozen, and each item in it.

---

## Testing

Test against a real database, such as in-memory SQLite or a local PostgreSQL:

```ruby
# test/test_helper.rb
Skyward.connect(ENV.fetch('TEST_DATABASE_URL'), check: false)
Skyward.migrate('db/migrate') # runs any migration the test database hasn't had, then checks the schema
```

```ruby
describe Todo do
  include Skyward::ORM::Transactional # each test runs in a transaction that's rolled back afterwards

  let(:list) { List.into(List).insert!(name: 'Home') }

  describe '.overdue' do
    it 'skips todos that are done' do
      late = Todo.into(Todo).insert!(title: 'Milk', list_id: list.id, due_on: Date.new(2026, 10, 1))
      Todo.insert!(title: 'Eggs', list_id: list.id, due_on: Date.new(2026, 10, 1), done: true)

      assert_equal [late], Todo.overdue(today: Date.new(2026, 10, 18)).to_a
    end
  end
end
```

`Skyward::ORM::Transactional` is for Minitest. It covers the rows `let` and `before` write, and every database the test switches to with `Skyward.using`. A `Skyward.transaction` in the test is a savepoint, so a violation it returns rolls back only its own writes.

Rows are values, so assertions compare them directly with `==`.

---

## CLI

Run these in your app's directory. They load its `boot.rb`, which loads your table classes and calls `Skyward.connect`.

| Command                                | Does                                                                          |
| -------------------------------------- | ----------------------------------------------------------------------------- |
| `skyward migration add_notes_to_todos` | compares your table classes with the database and writes the migration        |
| `skyward migration --empty backfill`   | writes an empty migration for SQL you write yourself                          |
| `skyward migrate`                      | runs pending migrations                                                       |
| `skyward rollback`                     | runs the `-- down` section of the latest migration                            |
| `skyward status`                       | lists migrations, and any differences between your classes and the database, and exits 1 if anything needs doing |
| `skyward scaffold todos`               | prints a table class for an existing table                                    |

To adopt an existing database, scaffold each table into a file, such as `skyward scaffold todos > app/todo.rb`, and review it. It doesn't guess from names or data, so on SQLite check the types: a boolean kept in an `INTEGER` column is scaffolded as an `Integer`.
