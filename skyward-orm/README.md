# Skyward ORM

> [!CAUTION]
> Skyward ORM is pre-1.0. Any release may change the API, so don't run it in production yet.

A Ruby ORM for PostgreSQL and SQLite where **a class is a table and its rows are values**.

It's half of Skyward. The other half is [Skyward API](../skyward-api/README.md), and you can use either without the other.

```ruby
require 'skyward/orm'

class Todo < Skyward::ORM::Record
  table :todos

  field :id, :integer, description: "The todo's id."
  field :title, :string, description: 'What needs doing.'
  field :done, :boolean, description: "Whether it's been ticked off.", default: false
end

Skyward.connect('sqlite://todos.db')

Todo.insert(title: 'Buy milk').returning.run
# => #<Todo id=1, title="Buy milk", done=false>

Todo.where(done: false).run
# => [#<Todo id=1, title="Buy milk", done=false>]

Todo.where(id: 1).update(done: true).run
# => 1
```

```sh
$ skyward migration create_todos   # writes the CREATE TABLE for you, from the class
$ skyward migrate
```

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

```ruby
class Todo < Skyward::ORM::Record
  table :todos

  field :id, :integer, description: "The todo's id."
  field :list_id, :integer, description: 'The list it belongs to.', references: List, on_delete: :cascade
  field :title, :string, description: 'What needs doing.', length: 1..200, example: 'Buy milk'
  field :priority, enum(:low, :normal, :high), description: 'How soon it matters.', default: :normal
  field :due_on, nullable(:date), description: 'The day it should be done by.'
  field :done, :boolean, description: "Whether it's been ticked off.", default: false
  field :created_at, :time, description: 'When it was added.', default: Skyward.sql('now()')

  index :list_id, :done

  def overdue?(today = Date.today) = !done && !due_on.nil? && due_on < today
end
```

A row is frozen, compares with `==`, and has `to_h`, `with` and pattern matching.

Each `field` is a column, with a [type](#types) and these options:

| Option         | What it does                                                                                       |
| -------------- | -------------------------------------------------------------------------------------------------- |
| `description:` | Says what the field is, in [Skyward API](../skyward-api/README.md)'s docs too.                     |
| `default:`     | The column's default: a value, or `Skyward.sql('...')` for an SQL expression.                      |
| `length:`      | A check constraint on the length of a string or bytes, such as `1..200` or `..10`.                 |
| `range:`       | A check constraint on a number.                                                                    |
| `references:`  | A foreign key to that table class's primary key.                                                   |
| `on_delete:`   | What deleting the referenced row does: `:cascade`, `:restrict`, `:set_null`, `:set_default` or `:no_action`. |
| `example:`     | An example for Skyward API's docs.                                                                 |

The rest is about the table:

| Declaration                                   | Means                                        |
| --------------------------------------------- | -------------------------------------------- |
| `primary_key :uuid`                           | the primary key, if it isn't `:id`           |
| `unique :email`                               | a unique constraint, on one or more columns  |
| `index :list_id, :done`                       | an index, on one or more columns             |
| `check :title, Skyward.sql("title <> 'TODO'")` | a check constraint, on any SQL expression    |

---

## Migrations

Change the class, and Skyward ORM writes the SQL that changes the database to match:

```
$ skyward migration create_todos
Todo has no table yet:
  + todos  7 columns, 1 reference, 1 check, 1 index
Wrote db/migrate/20261018093000_create_todos.sql. Review it, then run `skyward migrate`.
```

```sql
-- db/migrate/20261018093000_create_todos.sql
CREATE TABLE "todos" (
  "id"          bigint GENERATED ALWAYS AS IDENTITY CONSTRAINT "todos_pkey" PRIMARY KEY,
  "list_id"     bigint      NOT NULL CONSTRAINT "todos_list_id_fkey" REFERENCES "lists" ON DELETE CASCADE,
  "title"       text        NOT NULL CONSTRAINT "todos_title_check" CHECK (length("title") BETWEEN 1 AND 200),
  "priority"    text        NOT NULL DEFAULT 'normal',
  "due_on"      date,
  "done"        boolean     NOT NULL DEFAULT false,
  "created_at"  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX "todos_list_id_done_index" ON "todos" ("list_id", "done");

-- down
DROP TABLE "todos";
```

Later, add `field :notes, nullable(:string), description: 'Anything else.'` to `Todo` and run it again:

```
$ skyward migration add_notes_to_todos
Todo differs from the todos table:
  + notes  text NULL
Wrote db/migrate/20261019141500_add_notes_to_todos.sql. Review it, then run `skyward migrate`.
```

```sql
-- db/migrate/20261019141500_add_notes_to_todos.sql
ALTER TABLE "todos" ADD COLUMN "notes" text;

-- down
ALTER TABLE "todos" DROP COLUMN "notes";
```

Rename `notes` to `details`, make `due_on` a `:date`, and add `index :due_on`:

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
ALTER TABLE "todos" RENAME COLUMN "notes" TO "details";
-- TODO: backfill the NULLs in todos.due_on before it becomes NOT NULL
ALTER TABLE "todos" ALTER COLUMN "due_on" SET NOT NULL;
CREATE INDEX "todos_due_on_index" ON "todos" ("due_on");

-- down
DROP INDEX "todos_due_on_index";
ALTER TABLE "todos" ALTER COLUMN "due_on" DROP NOT NULL;
ALTER TABLE "todos" RENAME COLUMN "details" TO "notes";
```

- Migrations quote every table and column name, so a name can be an SQL keyword, such as `order`. In your own SQL, quote it yourself: `check :order, Skyward.sql('"order" > 0')`.
- Editing the up section of a migration that has run raises `Skyward::ORM::MigrationError`.
- Write your own with `skyward migration --empty backfill_priorities`, for a backfill, or for what a class can't declare, such as an index on an expression, one with a `WHERE`, or a generated column. `skyward migration` leaves those as they are.
- A generated column needs its own migration first, and then a `field` with its expression as the default, such as `default: Skyward.sql('lower(title)')`, so `insert` doesn't ask for it.

---

## Connecting

```ruby
Skyward.connect(ENV.fetch('DATABASE_URL'), pool: 10)
```

The URL is `postgres://...`, `sqlite://path/to/file.db` or `sqlite://:memory:`.

| Option                 | Default | What it does                                                                                                                              |
| ---------------------- | ------- | ----------------------------------------------------------------------------------------------------------------------------------------- |
| `pool:`                | `5`     | How many connections it opens at most. A query that waits 5 seconds for one raises `Skyward::ORM::PoolTimeout`.                            |
| `check:`               | `true`  | Compares your table classes with the database, below.                                                                                     |
| `default:`             | `true`  | Makes it the database every query uses. See [A second database](#a-second-database).                                                      |
| `instrument:`          | `nil`   | A hook around every statement. See [Instrumenting](#instrumenting).                                                                       |
| `prepared_statements:` | `true`  | Keeps prepared statements on each connection. Pass `false` behind PgBouncer before 1.22 in transaction pooling mode.                       |

When you connect, Skyward ORM compares every loaded table class with the database and refuses to start if a table, a column, its type or its nullability doesn't match.

### SQLite

- **Backups.** Connecting switches the file to [WAL mode](https://www.sqlite.org/wal.html), which keeps recent writes in a `-wal` file beside it. Back up with `VACUUM INTO`, because a copy of the database file alone can miss them. Keep the database on a local disk, as WAL doesn't work over a network.
- **One writer at a time.** A `Skyward.transaction` holds SQLite's write lock until it ends, even if it only reads. Another write or transaction waits 5 seconds for it, then raises `SQLite3::BusyException`, so keep transactions short.

### A second database

Pass `default: false`, so it doesn't replace the database every query uses:

```ruby
Skyward.connect(ENV.fetch('DATABASE_URL'), pool: 10)
REPLICA = Skyward.connect(ENV.fetch('REPLICA_URL'), pool: 10, default: false) #: Skyward::ORM::Database

Skyward.using(REPLICA) { Todo.where(done: false).run }
```

`Skyward.using` makes the database current for its block, for the current fiber and the fibers and threads it starts there. A query runs on the database that's current at its `run`, so call `run` inside the block.

### Instrumenting

`instrument:` takes a hook that Skyward ORM calls around every statement it sends:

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

## Running a query

Build a query in the order you'd write its SQL, then `run` it:

```ruby
Todo.where(done: false).order(:title).run                  # SELECT ... FROM todos WHERE done = false ORDER BY title
Todo.insert(title: 'Buy milk', list_id: 1).returning.run   # INSERT INTO todos ... RETURNING ...
Todo.where(id: 42).update(done: true).run                  # UPDATE todos SET done = true WHERE id = 42
Todo.where(done: true).delete.run                          # DELETE FROM todos WHERE done = true
```

**Nothing reaches the database until `run`**, so a write without one changes nothing. Each clause returns a new, frozen query, and each `run` runs it again.

`first`, `find_by`, `count` and `exists?` run a read themselves, since nothing can follow them.

---

## Reading

```ruby
open = Todo.where(done: false).order(created_at: :desc)

open.limit(20).run        # => Array[Todo]
open.first                # => Todo or nil
open.count                # => Integer, via COUNT(*)
open.exists?              # => bool
Todo.find_by(id: 42)      # => Todo or nil
Todo.all                  # => every row, as a query
```

| Ruby                                     | SQL                                                           |
| ---------------------------------------- | ------------------------------------------------------------- |
| `where(due_on: ..Date.today)`            | `due_on <= '2026-10-18'`                                      |
| `exclude(done: true)`                    | `NOT (done = true)`                                           |
| `where(done: false).or(priority: :high)` | `done = false OR priority = 'high'`                           |
| `where("title ILIKE ?", "%milk%")`       | `(title ILIKE '%milk%')`, with the value bound as a parameter |

- `exclude` keeps the rows where a nullable column is `NULL`: `exclude(due_on: Date.today)` includes todos with no `due_on`.
- `or` joins to everything before it: `where(a).where(b).or(c)` is `(a AND b) OR c`.
- Match the contents of a `:json` or list column with an SQL string, such as `where("? = ANY(tags)", "milk")` on PostgreSQL, or `where("EXISTS (SELECT 1 FROM json_each(tags) WHERE value = ?)", "milk")` on SQLite.

`distinct` reads each different row once, so it's mostly used with a [projection](#projections-joins-and-aggregates):

```ruby
TodoTitle = Skyward.data do
  pick Todo, :title
end

Todo.select(TodoTitle).distinct.run      # SELECT DISTINCT title FROM todos
Todo.select(TodoTitle).distinct.count    # SELECT COUNT(*) FROM (SELECT DISTINCT title FROM todos) AS counted
```

A distinct query can be ordered only by what it selects, which PostgreSQL enforces, and its `first` has no order of its own unless it selects the primary key. A write refuses it.

### Expressions

To compare two columns, or use a joined table's, write the column as an expression, `Todo[:due_on]`:

```ruby
Todo.join(List, list_id: :id).where(List[:name].eq('Home'))
Todo.where(Todo[:due_on].lt(Todo[:created_at]))
Todo.where(Todo[:due_on].lt(Date.today).or(Todo[:priority].eq(:high)), done: false)
Todo.join(List, list_id: :id).order(List[:name], Todo[:due_on].desc)
```

| Ruby                                        | SQL                                                                |
| ------------------------------------------- | ------------------------------------------------------------------ |
| `Todo[:due_on].lt(Date.today)`              | `due_on < '2026-10-18'`; `lte`, `gt` and `gte` are `<=`, `>` and `>=` |
| `Todo[:list_id].eq(3)`                      | `list_id = 3`                                                      |
| `Todo[:due_on].eq(nil)`                     | `due_on IS NULL`; an Array or a range works as it does in `where`  |
| `a.and(b)`, `a.or(b)`, `a.not`              | `a AND b`, `a OR b`, and `NOT a`, which keeps `NULL`s as `exclude` does |
| `Todo[:due_on].desc`                        | `due_on DESC`, in `order`                                          |
| `Todo[:id].count`, `Todo[:list_id].sum`     | `count(id)`, `sum(list_id)`                                        |
| `Todo[:due_on].min`, `Todo[:due_on].max`    | `min(due_on)`, `max(due_on)`                                       |
| `Skyward.fragment('lower(?)', Todo[:title])` | `lower(title)`                                                    |

- `where`, `exclude`, `or`, `having`, `group`, `order`, `join`, `left_join` and [`select`](#projections-joins-and-aggregates) take expressions. A condition is a comparison, a `:boolean` or `:untyped` column, a fragment, or a query that selects a `:boolean` column.
- `count`, `sum`, `min` and `max` make aggregate expressions, which `select`, `having` and `order` take. An aggregate of an aggregate, `sum` of a column that isn't a number, or a bare aggregate used as a condition raises `ArgumentError`.
- Use `eq`, not `==`, which Ruby answers with `false`. `where(false)` raises.
- Use `and` and `or`, not `&&` and `||`, which Ruby answers with just one of the two conditions.
- A column its table doesn't have raises `ArgumentError` straight away, as does a value its type doesn't take. A column of a table the query doesn't join raises when the query runs, so a scope can use it before the `join`; in a [`join`](#joins) condition it raises straight away.
- `Skyward.fragment` writes SQL that Skyward ORM has no method for, such as `coalesce` or `CASE`. Each `?` takes a value, which is bound, or another expression. Never build the SQL itself from user input.
- `exclude` and `not` negate an SQL string or a fragment as SQL does, so they leave out the rows where it's `NULL`.

An expression is a value, so a class method can return one to reuse. Annotate a condition as `Expression[bool]`:

```ruby
# rbs_inline: enabled
# @rbs use Skyward::ORM::*

class Todo < Skyward::ORM::Record
  # The table and its fields, as above.

  # @rbs today: Date
  # @rbs return: Expression[bool]
  def self.late(today: Date.today) = self[:due_on].lt(today)
end

Todo.where(Todo.late.or(Todo[:priority].eq(:high)))
```

### Joins

`join` takes a table class, a [table alias](#table-aliases) or a [named query](#a-query-as-a-table), and a condition joining it to the query. Give the condition as an [expression](#expressions), using columns of the starting table, any table already joined, and the one being joined, or as an SQL string with bound values:

```ruby
Todo.join(List, Todo[:list_id].eq(List[:id]))
Todo.left_join(List, Todo[:list_id].eq(List[:id]).and(List[:name].eq('Home')))
Todo.join(List, 'lists.name = ?', 'Home')
```

A condition naming any other table raises `ArgumentError`; that check covers an expression's columns, not an SQL string's text.

As a shorthand, `list_id: :id` means the starting table's `list_id` equals the joined table's `id`:

```ruby
Todo.join(List, list_id: :id)
```

Giving both columns and a condition raises `ArgumentError`.

`left_join` keeps a row that matches none of the joined table's rows, with that table's columns `NULL`, so a condition about the joined table belongs in its `ON` rather than `where`.

A join with no condition raises `ArgumentError`, so a forgotten condition never becomes a cross join. Use `cross_join` to pair every row of one table with every row of another:

```ruby
Todo.cross_join(List)
```


### Subqueries

A query that selects one column is a value you can use inside another query. Write one with `select` and a one-field `Skyward.data` class:

```ruby
ListId = Skyward.data do
  pick List, :id
end

home = List.where(name: 'Home').select(ListId)
Todo.where(list_id: home)
# SELECT ... FROM "todos" WHERE "list_id" IN (SELECT "id" FROM "lists" WHERE "name" = 'Home')
```

- A query used as a value must select exactly one column, or the query raises `ArgumentError`.
- `where(list_id: query)` and `or(list_id: query)` match with `IN (SELECT ...)`.
- `exclude(list_id: query)` keeps the rows where the column is `NULL`, and rows where the subquery returns `NULL`, which `NOT IN` would match against nothing.
- A query that selects one column works as an expression everywhere but `group`, so it compares with a column and can be selected: `Todo[:list_id].eq(home)`, or `select(TodoWithList, list_name: name)`, where `name` is `List.where(List[:id].eq(Todo[:list_id])).select(ListName)` and `ListName` picks `List`'s `:name`.
- A subquery can read the outer query's columns, through qualified columns such as `List[:id]`. Use a [table alias](#table-aliases) when the subquery reads the same table as the query around it.
- A subquery used as a value is `NULL` when it finds no row, so give the member it's selected into a nullable type.

`query.exists` is an `EXISTS (SELECT 1 ...)` condition for `where`, `exclude` and `select`:

```ruby
open = Todo.where(Todo[:list_id].eq(List[:id]), done: false).exists

List.where(open)      # lists with an open todo
List.exclude(open)    # lists with none
```

### Table aliases

`Todo.as(:other)` names a table: the base table of a query, or a joined one. A name that isn't a Symbol raises `ArgumentError`. `Todo.as(:other)[:title]` is a column of the aliased table.

```ruby
Todo.as(:other).where(done: true)             # SELECT ... FROM "todos" AS "other"
Todo.join(Todo.as(:other), list_id: :id)      # join todos to itself

later = Todo.as(:later)
Todo.where(
  later.where(later[:list_id].eq(Todo[:list_id])).where(later[:due_on].gt(Todo[:due_on])).exists
)
```

A table can be joined under more than one alias. Joining the same name twice raises `ArgumentError`.

### Scopes are class methods

```ruby
# rbs_inline: enabled
# @rbs use Skyward::ORM::*

class Todo < Skyward::ORM::Record
  # The table and its fields, as above.

  # @rbs return: Query[Todo]
  def self.open = where(done: false).order(created_at: :desc)

  # @rbs today: Date
  # @rbs return: Query[Todo]
  def self.overdue(today: Date.today) = open.where(due_on: ...today)
end

Todo.overdue.run
Todo.open.where(list_id: 3)                # start from a scope, then narrow it
Todo.where(list_id: 3).merge(Todo.open)    # or combine two queries with merge
```

In a `merge`, the other query's `limit` and `offset` replace this one's, and its `where` and `having` conditions join to this one's with `AND`. The other query's table alias is ignored, so merging raises `ArgumentError` when the two aliases differ and the other query names its own table's columns, as `Todo[:done]` or a `join` on columns does. Merging queries that start from two different [named queries](#a-query-as-a-table) of one name raises `ArgumentError` too.

### Seeing the SQL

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
lists = List.order(:name).run
todos = Todo.where(list_id: lists.map(&:id)).run.group_by(&:list_id)

lists.map { |list| ListWithTodos.new(**list.to_h, todos: todos.fetch(list.id, [])) }
```

---

## Projections, joins and aggregates

When you want a different shape, define it with `Skyward.data` and `select` it. `pick` takes fields from a table class, and `field` adds new ones:

```ruby
TodoTitle = Skyward.data do
  pick Todo, :id, :title
end

Todo.where(done: false).select(TodoTitle).run
# SELECT id, title FROM todos WHERE done = false
# => Array[TodoTitle]
```

A field reads the column with the same name. Anything else takes an [expression](#expressions) or an SQL string:

```ruby
TodoWithList = Skyward.data do
  pick Todo, :id, :title
  field :list_name, :string, description: "The list's name."
end

Todo.join(List, list_id: :id).select(TodoWithList, list_name: List[:name]).run
# SELECT todos.id, todos.title, lists.name AS list_name
# FROM todos JOIN lists ON todos.list_id = lists.id

OpenCount = Skyward.data do
  pick Todo, :list_id
  field :open, :integer, description: 'How many todos are open.'
end

Todo.where(done: false).group(:list_id).select(OpenCount, open: Todo[:id].count).run
# SELECT list_id, count(todos.id) AS open FROM todos WHERE done = false GROUP BY list_id
```

`group` takes expressions beside column names, including a joined table's columns, and `having` takes the same conditions as `where`; a `group` argument that is neither a column nor an expression raises `ArgumentError`. `count` on a grouped query counts the groups `having` leaves:

```ruby
ListOpen = Skyward.data do
  field :name, :string, description: "The list's name."
  field :open, :integer, description: 'How many todos are open.'
end

Todo.join(List, list_id: :id)
    .where(done: false)
    .group(List[:name])
    .having(Todo[:id].count.gt(5))
    .select(ListOpen, name: List[:name], open: Todo[:id].count).run
# SELECT lists.name AS name, count(todos.id) AS open FROM todos
# JOIN lists ON todos.list_id = lists.id
# WHERE done = false GROUP BY lists.name HAVING count(todos.id) > 5
```

An SQL string goes into the query exactly as written: never build one from user input. To bind a value, use a fragment, such as `title: Skyward.fragment('coalesce(?, ?)', Todo[:title], fallback)`.

A joined table's columns always need an expression or an SQL string.

### A query as a table

`as` names a query that has a `select`, which you can then start from or join like a table. Its columns are the fields of its row class, with their types:

```ruby
open_counts = Todo.where(done: false).group(:list_id).select(OpenCount, open: Todo[:id].count).as(:open_counts)

open_counts.where(open_counts[:open].gt(5)).run    # => Array[OpenCount]

List.join(open_counts, id: :list_id).select(ListOpen, name: List[:name], open: open_counts[:open]).run
# SELECT lists.name AS name, open_counts.open AS open FROM lists
# JOIN (SELECT list_id, count(todos.id) AS open FROM todos WHERE done = false GROUP BY list_id) AS open_counts
# ON lists.id = open_counts.list_id
```

`with` writes the named query's SQL in a `WITH` clause instead, so more than one part of the query can read it:

```ruby
Average = Skyward.data do
  field :average, :float, description: 'The average number of open todos in a list.'
end

average = open_counts.select(Average, average: Skyward.fragment('avg(?)', open_counts[:open]))

List.with(open_counts)
    .join(open_counts, id: :list_id)
    .where(open_counts[:open].gt(average))
    .select(ListOpen, name: List[:name], open: open_counts[:open]).run
# WITH open_counts AS (SELECT list_id, count(todos.id) AS open FROM todos WHERE done = false GROUP BY list_id)
# SELECT lists.name AS name, open_counts.open AS open FROM lists
# JOIN open_counts ON lists.id = open_counts.list_id
# WHERE open_counts.open > (SELECT avg(open_counts.open) FROM open_counts)
```

- `with` only declares the query: still start from it or join it. It takes several, and each can read the ones before it.
- Giving two different queries one name in `with`, or also reading a table or another query by a name it declares, raises `ArgumentError`.
- A named query has no primary key, so its `first` has no order unless you give one.
- A named query is only read: `update`, `update_each` and `delete` refuse it, as they refuse a query with `with`.
- The name must be a Symbol.

---

## Raw SQL

```ruby
Overdue = Skyward.data do
  pick Todo, :title
  field :days_late, :integer, description: 'How many days late it is.'
end

Skyward.query(Overdue, <<~SQL, Date.today).run
  SELECT title, current_date - due_on AS days_late
  FROM todos
  WHERE due_on < ? AND NOT done
  ORDER BY days_late DESC
SQL
# => Array[Overdue]
```

If you leave out the class, `run` returns an array of symbol-keyed hashes. It raises `Skyward::ORM::ViolationError` when the SQL breaks a constraint.

---

## Writing

A write's `run` returns how many rows it changed, unless you ask for rows with `returning`:

```ruby
Todo.insert(title: 'Buy milk', list_id: 1).run                                         # => 1
Todo.insert_all([{ title: 'Eggs', list_id: 1 }, { title: 'Bread', list_id: 1 }]).run   # => Integer, the rows inserted
Todo.where(id: 42).update(done: true).run                                              # => Integer, the rows updated
Todo.where(done: true).delete.run                                                      # => Integer, the rows deleted
Todo.update_each([{ id: 1, title: 'Eggs' }, { id: 2, title: 'Bread' }]).run            # => Integer, the rows updated
```

`returning` gives you the table's own rows, with every column. For fewer columns, pass it a `Skyward.data` class whose fields are all columns of the table. It comes last, just before `run`:

```ruby
Id = Skyward.data do
  pick Todo, :id
end

Todo.insert(title: 'Buy milk', list_id: 1).returning.run                                             # => Todo, every column
Todo.insert(title: 'Buy milk', list_id: 1).returning(Id).run                                         # => Id, RETURNING "id"
Todo.insert_all([{ title: 'Eggs', list_id: 1 }, { title: 'Bread', list_id: 1 }]).returning(Id).run   # => Array[Id], the inserted rows' ids
Todo.where(id: 42).update(done: true).returning.run                                                  # => Array[Todo], the updated rows
Todo.where(done: true).delete.returning(Id).run                                                      # => Array[Id], the deleted rows' ids
```

Every row given to `insert_all` needs the same columns, and the rows it returns are in no promised order.

`update` gives every row it matches the same values. `update_each` gives each row its own, in one statement:

```ruby
changes = [{ id: 1, title: 'Buy oat milk' }, { id: 2, title: 'Buy rye bread' }]

Todo.update_each(changes).run                                  # => 2
Todo.where(done: false).update_each(changes).returning.run     # => Array[Todo], leaving finished todos alone
```

Each row is matched on the primary key, and only the other columns it gives change. A row that doesn't exist is skipped, not inserted. It raises `ArgumentError` when a row lacks the primary key or has nothing else, when rows have different columns or share a key, and when they need more bound values than the database takes in one statement. No rows change nothing. The rows `returning` gives are in no promised order.

To change the whole table, say so with `Todo.all`:

```ruby
Todo.where(**filters).delete.run   # ArgumentError when filters is empty
Todo.all.update(done: false).run   # every todo
```

### When the database says no

A write's `run` returns its count or rows, or a `Skyward::ORM::Violation`:

```ruby
result = User.insert(email:).returning.run
case result
when User then created result
else result.kind == :unique ? conflict('That email is already registered') : unprocessable(result.message)
end
```

`Skyward::ORM::Violation` has `kind` (`:unique`, `:foreign_key`, `:not_null` or `:check`), `constraint` (its name, or `nil` when the database doesn't say), `columns` and the database's `message`.

`run!` raises `Skyward::ORM::ViolationError` instead. Only a write has it.

### When the row already exists

```ruby
# INSERT INTO follows (...) VALUES (...) ON CONFLICT DO NOTHING
Follow.insert(follower_id: 1, followed_id: 2).on_conflict_do_nothing.run      # => 1, or 0 if it was there

# INSERT INTO users (...) VALUES (...) ON CONFLICT (email) DO UPDATE SET name = excluded.name
User.insert(email:, name:).on_conflict_do_update(:email, set: %i[name]).run   # => 1, inserted or updated
```

`on_conflict_do_nothing` covers every unique constraint, or only the columns you give it.

`on_conflict_do_update` takes the columns that conflict, which must be the primary key's or a unique constraint's, and in `set:` the ones to change on the existing row, each to the value the insert gave it. The insert must still be a whole row.

With `returning`, `on_conflict_do_nothing` returns only the rows it inserted, so an `insert` returns `nil` when the row was already there. `on_conflict_do_update` returns the row either way, so setting a column that conflicts to itself finds or creates one:

```ruby
Follow.insert(follower_id: 1, followed_id: 2).on_conflict_do_nothing.returning(Id).run         # => Id, or nil if it was there
Tag.insert(name: 'ruby').on_conflict_do_update(:name, set: %i[name]).returning.run!            # => Tag, new or not
Tag.insert_all([{ name: 'ruby' }, { name: 'sql' }]).on_conflict_do_nothing.returning(Id).run   # => Array[Id], the new tags' ids
```

---

## Transactions

```ruby
Skyward.transaction do
  list = List.insert(name: 'Groceries').returning.run!
  Todo.insert(title: 'Milk', list_id: list.id).run!
end
```

It rolls back if the block raises, **or if it returns a `Skyward::ORM::Violation`**, so a write that's refused can end the block with its violation:

```ruby
result = Skyward.transaction do
  user = User.insert(email:).returning.run
  case user
  when User then Membership.insert(user_id: user.id, team_id:).run
  else user # a violation: rolls back, then returns it
  end
end
```

- A `Skyward.transaction` inside another is a savepoint, which rolls back only its own writes.
- A transaction belongs to the fiber that opened it. A fiber or thread started in the block that queries raises `FiberError`, so return its result to the block, or let it start its own transaction. On SQLite return the result, since a second transaction can't begin until the block's ends.

---

## Types

| Type                             | In Ruby                | PostgreSQL                 | Also compatible on PostgreSQL | SQLite                 |
| -------------------------------- | ---------------------- | -------------------------- | ----------------------------- | ---------------------- |
| `:integer`                       | `Integer`              | `bigint`                   | `integer`, `smallint`         | `INTEGER`              |
| `:int32`                         | `Integer`              | `integer`                  |                               | `INTEGER`              |
| `:int16`                         | `Integer`              | `smallint`                 |                               | `INTEGER`              |
| `:float`                         | `Float`                | `double precision`         | `real`                        | `REAL`                 |
| `:decimal`                       | `BigDecimal`           | `numeric`                  | `numeric(p,s)`                | `TEXT COLLATE decimal` |
| `:string`                        | `String`               | `text`                     | `varchar`, `uuid`, `citext`   | `TEXT`                 |
| `:uuid`                          | `String`               | `uuid`                     |                               | `TEXT`                 |
| `:bytes`                         | binary `String`        | `bytea`                    |                               | `BLOB`                 |
| `:boolean`                       | `true` or `false`      | `boolean`                  |                               | `INTEGER` (0/1)        |
| `:date`                          | `Date`                 | `date`                     |                               | `TEXT` (ISO 8601)      |
| `:time`                          | `Time`                 | `timestamptz`              | `timestamp`                   | `TEXT` (ISO 8601)      |
| `enum(:low, :high)`              | a Symbol               | `text`                     | `varchar`                     | `TEXT`                 |
| `enum('low', 'high')`            | a String               | `text`                     | `varchar`                     | `TEXT`                 |
| `enum(12, 24)`                   | an `Integer`           | `bigint`                   | `integer`, `smallint`         | `INTEGER`              |
| `nullable(:string)`              | the value or `nil`     | a nullable column          |                               | a nullable column      |
| `:json`                          | `Hash`                 | `jsonb`                    | `json`                        | `TEXT` (JSON)          |
| `[:string]`                      | `Array`                | `text[]`                   | a compatible type, with `[]`  | `TEXT` (JSON)          |
| `:untyped`                       | what the driver returns | the type you write in the migration |                      | the same               |

Edit a migration's column to a compatible type and Skyward ORM keeps it. On SQLite, a compatible type is any with the same affinity, such as `varchar(255)` for `TEXT`, or `BOOLEAN`, `DATE` and `DATETIME` for `:boolean`, `:date` and `:time`.

A `:time` is stored to the microsecond.

### Enums

Skyward ORM checks an `enum`'s values itself, not with a constraint, so changing them needs no schema migration. Writing any other value raises `ArgumentError`, and reading one, which other SQL or another version of your app can have stored, raises `TypeError`:

```
Todo.priority is :low | :normal | :high, but the database holds "urgent"
```

- **To add a value** while an older version of your app is still running, deploy the new `enum` before anything writes the value, because the older version can't read it.
- **To remove a value**, stop writing it, then change the rows that hold it, in a [migration](#migrations) you write with `--empty`, and only then take it out of the `enum`.
- **To rename a value**, add the new one, then remove the old one, as above.

To have the database refuse other values too, declare a `check`. Changing the values then needs a migration:

```ruby
check :priority, Skyward.sql("priority IN ('low', 'normal', 'high')")
```

### JSON

The Hash's keys are Strings, and its values what JSON holds: `nil`, booleans, Integers, finite Floats, Strings, and Arrays and Hashes of these. Convert anything else, such as a Symbol or a `Time`, before you write it.

### Decimals

Write a `:decimal` column a `BigDecimal` or an Integer, not a `Float`.

On SQLite the column is `TEXT COLLATE decimal`, which compares and orders by value in your own SQL too. Its arithmetic and `sum` return inexact numbers, so a `:decimal` column's `sum` aggregate writes `decimal_sum` there and `sum` on PostgreSQL, with the decimal collation where it compares:

```ruby
Spent = Skyward.data do
  pick Product, :shop_id
  field :total, :decimal, description: 'What the products cost.'
end

Product.where(price: 10..).group(:shop_id).having(Product[:price].sum.gt(BigDecimal(9)))
       .select(Spent, total: Product[:price].sum).run
```

To compare a computed value written in your own SQL, give it the collation back: `HAVING CAST(decimal_sum(price) AS TEXT) COLLATE decimal > ?`. A [fragment](#expressions) gets it when you compare it with a `BigDecimal` or a `:decimal` column, so give it `BigDecimal(9)`, not `9`. Two fragments, or a fragment in `order`, need it in their SQL.

### Bytes

A row holds `:bytes` as a String in binary encoding (`Encoding::BINARY`), so compare it with another String's `.b`.

In an SQL string or `Skyward.query`, bind bytes as `value.b` on SQLite, and on PostgreSQL write `decode(?, 'hex')` and bind `value.unpack1("H*")`.

### Lists

A list's items are `:integer`, `:float`, `:decimal`, `:string`, `:boolean`, `:date`, `:time` or an enum.

### Type checking

`skyward signatures` writes RBS signatures for your table and data classes to `sig/generated`, so [Steep](https://github.com/soutaro/steep) can check your code. It needs `rbs-inline` in your bundle.

---

## Testing

```ruby
# test/test_helper.rb
Skyward.connect(ENV.fetch('TEST_DATABASE_URL'), check: false)
Skyward.migrate('db/migrate') # runs any migration the test database hasn't had, then checks the schema
```

```ruby
describe Todo do
  include Skyward::ORM::Transactional # each test runs in a transaction that's rolled back afterwards

  let(:list) { List.insert(name: 'Home').returning.run! }

  describe '.overdue' do
    it 'skips todos that are done' do
      late = Todo.insert(title: 'Milk', list_id: list.id, due_on: Date.new(2026, 10, 1)).returning.run!
      Todo.insert(title: 'Eggs', list_id: list.id, due_on: Date.new(2026, 10, 1), done: true).run!

      assert_equal [late], Todo.overdue(today: Date.new(2026, 10, 18)).run
    end
  end
end
```

`Skyward::ORM::Transactional` is for Minitest.

---

## CLI

These load your app's `boot.rb`, which loads your table classes and calls `Skyward.connect`.

| Command                                | Does                                                                          |
| -------------------------------------- | ----------------------------------------------------------------------------- |
| `skyward migration add_notes_to_todos` | compares your table classes with the database and writes the migration        |
| `skyward migration --empty backfill`   | writes an empty migration for SQL you write yourself                          |
| `skyward migrate`                      | runs pending migrations                                                       |
| `skyward rollback`                     | runs the `-- down` section of the latest migration                            |
| `skyward status`                       | lists migrations, and any differences between your classes and the database, and exits 1 if anything needs doing |
| `skyward scaffold todos`               | prints a table class for an existing table                                    |

`scaffold` doesn't guess from names or data: on SQLite, a boolean kept in an `INTEGER` column is scaffolded as an `:integer`. A text column with a check that lists its values is scaffolded as an `enum` and that `check`.
