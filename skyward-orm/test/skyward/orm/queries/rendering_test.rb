# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Queries::Rendering do
  terms = Skyward::ORM::Queries::Terms
  todo = TablesFixtures::Todo
  list = TablesFixtures::List
  product = TablesFixtures::Product
  today = Date.new(2026, 10, 18)
  late = '"todos"."due_on" < ?1'

  let(:adapter) do
    Module.new do
      extend Skyward::ORM::Adapters::SQLite

      def self.placeholder(position) = "?#{position}"
    end
  end
  let(:joins) { [] }
  let(:done) { todo[:done] }
  let(:overdue) { todo[:due_on].lt(today) }
  let(:unordered) { todo[:due_on].lt(todo[:created_at]) }
  let(:first) { todo[:id].eq(1) }
  let(:other) { list[:id].eq(1) }
  let(:raw) { Skyward.fragment('a > b') }
  let(:rendering) { Skyward::ORM::Queries::Rendering.new(adapter, TestDatabase.source(todo), joins) }
  let(:products) { Skyward::ORM::Queries::Rendering.new(adapter, TestDatabase.source(TablesFixtures::Product), []) }
  let(:price) { TablesFixtures::Product[:price] }

  let(:plan) do
    Skyward::ORM::Queries::Plan.new(
      source: TestDatabase.source(todo),
      joins: [],
      row: todo,
      expressions: {},
      distinct: false,
      conditions: [],
      orders: [],
      groups: [],
      having: [],
      limit: nil,
      offset: nil,
      ctes: []
    )
  end
  let(:scalar_plan) { plan.with(row: TablesFixtures::TodoId) }

  define_method(:joined) do |keyword|
    [Skyward::ORM::Queries::Clauses::Join.new(keyword:, source: TestDatabase.source(list), conditions: [])]
  end

  define_method(:operand) { |expression| rendering.operand(terms.shape(adapter, expression.term).first) }

  define_method(:where) do |*expressions|
    rendering.where(terms.shapes(adapter, expressions.flat_map(&:conditions)).first)
  end

  define_method(:having) do |*expressions|
    rendering.having(terms.shapes(adapter, expressions.flat_map(&:conditions)).first)
  end

  describe '#placeholder' do
    it 'numbers each one after the last' do
      assert_equal %w[?1 ?2], [rendering.placeholder, rendering.placeholder]
    end
  end

  describe '#bind' do
    it 'numbers a bound by its index, and keeps the highest for the placeholders after it' do
      assert_equal ['?2', '?1', '?3'],
                   [rendering.operand(terms::Bound.new(index: 2)),
                    rendering.operand(terms::Bound.new(index: 1)), rendering.placeholder]
    end
  end

  describe '#qualified' do
    it 'is the quoted name alone without a join' do
      assert_equal '"title"', rendering.qualified(:title)
    end

    describe 'with a join' do
      let(:joins) { joined('JOIN') }

      it "has the table's name before it" do
        assert_equal ['"todos"."title"', '"lists"."name"'],
                     [rendering.qualified(:title), rendering.qualified(:name, list)]
      end
    end
  end

  describe '#operand' do
    describe 'for a column' do
      it "refuses a column of an alias the query doesn't join" do
        column = terms::Column.new(table: todo, name: :title, qualified: true, alias_name: :other)

        assert_raises_with_message(
          ArgumentError,
          "TablesFixtures::Todo can't use TablesFixtures::Todo.title, " \
          "since the query doesn't join TablesFixtures::Todo as :other"
        ) do
          rendering.operand(column)
        end
      end

      it 'finds a column of the query around it' do
        outer = Skyward::ORM::Queries::Rendering.new(adapter, TestDatabase.source(todo), [])
        inner = Skyward::ORM::Queries::Rendering.new(adapter, TestDatabase.source(list), [], outer:)

        assert_equal '"todos"."id"', inner.operand(todo[:id].term)
      end

      it "refuses one of a table the query doesn't join" do
        assert_raises_with_message(
          ArgumentError,
          "TablesFixtures::Todo can't use TablesFixtures::List.name, since the query doesn't join TablesFixtures::List"
        ) do
          operand(list[:name])
        end
      end

      it "names its table, so a subquery's own column of that name can't take its place" do
        assert_equal '(EXISTS (SELECT 1 FROM steps WHERE todo_id = "todos"."id"))',
                     operand(Skyward.fragment('EXISTS (SELECT 1 FROM steps WHERE todo_id = ?)', todo[:id]))
      end

      describe 'of a joined table' do
        let(:joins) { joined('JOIN') }

        it 'names that table' do
          assert_equal '"lists"."name"', operand(list[:name])
        end
      end
    end

    it 'is raw SQL as it was given' do
      assert_equal 'count(*)', rendering.operand(terms::Raw.new(sql: 'count(*)'))
    end

    describe 'for an aggregate' do
      it 'writes count, min and max, and sum of a number' do
        assert_equal(
          ['count("todos"."id")', 'min("todos"."due_on")', 'max("todos"."id")', 'sum("todos"."id")'],
          [todo[:id].count, todo[:due_on].min, todo[:id].max, todo[:id].sum].map { |expression| operand(expression) }
        )
      end

      it 'writes a sum of a decimal column with the adapter, and compares it as a decimal' do
        summed = products.operand(terms.shape(adapter, price.sum.term).first)

        compared = products.operand(terms.shape(adapter, price.sum.gt(BigDecimal(9)).term).first)

        assert_equal ['CAST(decimal_sum("products"."price") AS TEXT) COLLATE decimal',
                      '(CAST(decimal_sum("products"."price") AS TEXT) COLLATE decimal > ?1)'],
                     [summed, compared]
      end

      it 'gives a decimal min or max the decimal collation' do
        lowest = products.operand(terms.shape(adapter, price.min.term).first)
        highest = products.operand(terms.shape(adapter, price.max.term).first)

        assert_equal ['CAST(min("products"."price") AS TEXT) COLLATE decimal',
                      'CAST(max("products"."price") AS TEXT) COLLATE decimal'],
                     [lowest, highest]
      end
    end

    it 'compares a fragment as a decimal the way the adapter does' do
      price = Skyward.fragment('coalesce(price, 0)')

      assert_equal '(CAST((coalesce(price, 0)) AS TEXT) COLLATE decimal > ?1)', operand(price.gt(BigDecimal(9)))
    end

    describe 'for a fragment' do
      it 'puts its closing parenthesis after a -- comment on a line of its own' do
        assert_equal "(1 -- one\n)", operand(Skyward.fragment('1 -- one'))
      end

      it 'writes the expressions in it where their ? was, numbering its values around them' do
        inner = Skyward.fragment('coalesce(?, ?)', todo[:due_on], today)

        assert_equal '(?1, (coalesce("todos"."due_on", ?2)), ?3)', operand(Skyward.fragment('?, ?, ?', 1, inner, 2))
      end
    end

    it 'groups a condition in parentheses' do
      assert_equal "(#{late})", operand(overdue)
    end
  end

  describe 'with subqueries' do
    let(:scalar) { terms::Scalar.new(plan: scalar_plan) }
    let(:in_query) { terms::Comparison.new(left: todo[:list_id].term, operator: 'IN', right: scalar) }

    it 'writes a scalar query in parentheses' do
      assert_equal '(SELECT "id" FROM "todos")', rendering.operand(scalar)
    end

    it 'matches a column against the query with IN' do
      assert_equal 'WHERE "todos"."list_id" IN (SELECT "id" FROM "todos")', rendering.where([in_query])
    end

    it 'writes EXISTS with SELECT 1' do
      assert_equal 'WHERE EXISTS (SELECT 1 FROM "todos")', rendering.where([terms::Exists.new(plan: scalar_plan)])
    end

    it 'negates EXISTS with NOT alone' do
      assert_equal 'WHERE NOT (EXISTS (SELECT 1 FROM "todos"))',
                   rendering.where(
                     [terms::Exists.new(plan: scalar_plan).then do |e|
                       terms::Negation.new(conditions: [e])
                     end]
                   )
    end

    it 'keeps the NULL rows when negating an IN query' do
      assert_equal 'WHERE NOT (("todos"."list_id" IN (SELECT "id" FROM "todos")) IS TRUE)',
                   rendering.where([terms::Negation.new(conditions: [in_query])])
    end
  end

  describe 'with an alias' do
    it 'names an aliased table in FROM' do
      assert_equal 'FROM "todos" AS "t"',
                   Skyward::ORM::Queries::Rendering.new(adapter, TestDatabase.source(todo, alias_name: :t), [])
                                                   .from(plan.with(source: TestDatabase.source(todo, alias_name: :t)))
    end

    it "qualifies a joined table's column with its alias" do
      joins = [Skyward::ORM::Queries::Clauses::Join.new(
        keyword: 'JOIN',
        source: TestDatabase.source(list, alias_name: :l),
        conditions: [terms::Comparison.new(left: todo[:list_id].term, operator: '=', right: list.as(:l)[:id].term)]
      )]
      aliased_rendering = Skyward::ORM::Queries::Rendering.new(adapter, TestDatabase.source(todo), joins)

      assert_equal ['"l"."name"', %(FROM "todos" JOIN "lists" AS "l" ON "todos"."list_id" = "l"."id")],
                   [aliased_rendering.operand(list.as(:l)[:name].term), aliased_rendering.from(plan)]
    end
  end

  describe 'with a subquery placeholder' do
    it 'shares placeholder numbering with the outer renderer' do
      bound = terms::Comparison.new(left: todo[:title].term, operator: '=', right: :bound)
      scalar = terms::Scalar.new(plan: scalar_plan.with(conditions: [bound]))
      sql = '(SELECT "id" FROM "todos" WHERE "todos"."title" = ?1)'

      assert_equal [sql, '?2'], [rendering.operand(scalar), rendering.placeholder]
    end
  end

  describe 'with a reloaded table class' do
    it 'finds a column by its table name' do
      reloaded = Class.new(Skyward::ORM::Record) do
        table :todos
        field :id, :untyped, description: 'The id.'
      end

      assert_equal '"todos"."id"', rendering.operand(reloaded[:id].term)
    end
  end

  describe 'for a decimal scalar query' do
    let(:scalar) { terms::Scalar.new(plan: plan.with(source: TestDatabase.source(product), row: TablesFixtures::ProductPrice)) }
    let(:rendering) { Skyward::ORM::Queries::Rendering.new(adapter, TestDatabase.source(product), []) }

    it 'writes the query alone' do
      assert_equal '(SELECT "price" FROM "products")', rendering.operand(scalar)
    end

    it 'collates it as a decimal when compared' do
      assert_equal 'CAST((SELECT "price" FROM "products") AS TEXT) COLLATE decimal',
                   rendering.operand(terms::Decimal.new(term: scalar))
    end

    it 'keeps an IN query bare' do
      comparison = terms::Comparison.new(left: product[:price].term, operator: 'IN', right: scalar)
      sql = 'WHERE "products"."price" IN (SELECT "price" FROM "products")'

      assert_equal sql, rendering.where([comparison])
    end

    it 'collates it as a decimal when ordering' do
      sql = 'CAST((SELECT "price" FROM "products") AS TEXT) COLLATE decimal ASC'

      assert_equal sql, rendering.ordered(terms::Ordering.new(term: scalar, direction: :asc))
    end
  end

  describe '#ordered' do
    it 'is the operand and its direction' do
      assert_equal '"todos"."title" DESC', rendering.ordered(todo[:title].desc)
    end
  end

  describe '#where' do
    it 'is nothing without conditions' do
      assert_nil rendering.where([])
    end

    it 'joins conditions with AND' do
      assert_equal %(WHERE #{late} AND "todos"."done"), where(overdue.and(done))
    end

    it 'groups an or beside another condition in parentheses' do
      either = done.or(overdue)

      assert_equal [%(WHERE "todos"."done" OR #{late}),
                    'WHERE ("todos"."done" OR "todos"."due_on" < ?2) AND "todos"."done"'],
                   [where(either), where(either, done)]
    end

    it 'groups several conditions on either side of an or in parentheses' do
      pair = done.and(todo[:title].eq('Buy milk'))

      assert_equal 'WHERE ("todos"."done" AND "todos"."title" = ?1) OR ("todos"."done" AND "todos"."title" = ?2)',
                   where(pair.or(pair))
    end

    it 'chains ors without parentheses' do
      assert_equal 'WHERE "todos"."done" OR "todos"."done" OR "todos"."done"', where(done.or(done).or(done))
    end

    it 'compares a group of conditions in parentheses' do
      assert_equal 'WHERE ("todos"."done" AND "todos"."id" = ?1) = ?2', where(done.and(first).eq(true))
    end

    describe 'with an Array match' do
      it 'matches nothing for an empty Array' do
        assert_equal 'WHERE 1 = 0', where(todo[:id].eq([]))
      end

      it 'writes each bound value by its index' do
        bindings = Skyward::ORM::Queries::Terms::Bindings.new(adapter, grouped: [])
        shaped, = terms.shape(adapter, terms.match(todo[:id].term, [1, 2]).first, bindings:)

        assert_equal 'WHERE "todos"."id" IN (?1, ?2)', rendering.where([shaped])
      end

      it 'is IS NULL for only nil' do
        assert_equal 'WHERE "todos"."due_on" IS NULL', where(todo[:due_on].eq([nil]))
      end

      it 'numbers the values of a fragment again for its IS NULL' do
        assert_equal 'WHERE ((lower(?1)) IN (?2) OR (lower(?3)) IS NULL)',
                     where(Skyward.fragment('lower(?)', 'MILK').eq(['milk', nil]))
      end

      it 'is IN otherwise' do
        assert_equal 'WHERE "todos"."id" IN (?1, ?2)', where(todo[:id].eq([1, 2]))
      end
    end

    describe 'with a negation' do
      it 'negates a fragment with NOT alone' do
        assert_equal 'WHERE NOT ((a > b))', where(raw.not)
      end

      it 'keeps the rows where two compared columns are NULL, with IS TRUE' do
        assert_equal 'WHERE NOT (("todos"."due_on" < "todos"."created_at") IS TRUE)', where(unordered.not)
      end

      it 'keeps the rows where a compared fragment is NULL, with IS TRUE' do
        assert_equal(
          ['WHERE NOT (((lower(title)) = ?1) IS TRUE)', 'WHERE NOT (((lower(title)) IN (?2)) IS TRUE)'],
          ['milk', ['milk']].map { |value| where(Skyward.fragment('lower(title)').eq(value).not) }
        )
      end

      it 'keeps the rows where a boolean column is NULL, with IS TRUE' do
        assert_equal 'WHERE NOT (("todos"."done") IS TRUE)', where(done.not)
      end

      it 'negates a fragment as SQL does whatever is beside it' do
        assert_equal(
          ['WHERE NOT (NOT ((a > b)))',
           'WHERE NOT ((a > b) OR "todos"."id" = ?1)',
           'WHERE NOT ((a > b) OR ("todos"."due_on" < ?2) IS TRUE)',
           'WHERE NOT ((a > b) AND ("todos"."due_on" < "todos"."created_at") IS TRUE)'],
          [raw.not, raw.or(first), raw.or(overdue), raw.and(unordered)].map { |expression| where(expression.not) }
        )
      end

      it "negates a column that can't be NULL with NOT" do
        assert_equal 'WHERE NOT ("todos"."id" = ?1)', where(first.not)
      end

      it 'negates a comparison with a Bound without IS TRUE' do
        compared = terms::Comparison.new(left: todo[:id].term, operator: '=', right: terms::Bound.new(index: 1))
        negated = Skyward::ORM::Expression.new(terms::Negation.new(conditions: [compared]))

        assert_equal 'WHERE NOT ("todos"."id" = ?1)', where(negated)
      end

      it 'keeps the NULL rows of a nullable column' do
        assert_equal 'WHERE (NOT ("todos"."due_on" IN (?1)) OR "todos"."due_on" IS NULL)',
                     where(todo[:due_on].eq([today]).not)
      end

      it 'keeps the NULL rows of a nullable column matched with a range, once' do
        assert_equal 'WHERE (NOT ("todos"."due_on" >= ?1 AND "todos"."due_on" < ?2) OR "todos"."due_on" IS NULL)',
                     where(todo[:due_on].eq(today...(today + 1)).not)
      end

      it 'keeps the NULL rows of an untyped column' do
        column = terms::Column.new(table: TablesFixtures::Typed, name: :untyped, qualified: false, alias_name: nil)
        negated = Skyward::ORM::Expression.new(column).eq('a').not

        assert_equal 'WHERE (NOT ("untyped" = ?1) OR "untyped" IS NULL)', where(negated)
      end

      it 'leaves out the NULL rows it matched' do
        assert_equal(
          ['WHERE NOT ("todos"."due_on" IS NULL)',
           'WHERE NOT (("todos"."due_on" IN (?1) OR "todos"."due_on" IS NULL))'],
          [nil, [today, nil]].map { |value| where(todo[:due_on].eq(value).not) }
        )
      end

      describe 'on a joined table' do
        let(:joins) { joined('JOIN') }

        it "negates a column that can't be NULL with NOT" do
          assert_equal 'WHERE NOT ("lists"."id" = ?1)', where(other.not)
        end
      end

      describe 'on a left joined table' do
        let(:joins) { joined('LEFT JOIN') }

        it 'keeps the NULL rows of a left joined alias when negating it' do
          join = Skyward::ORM::Queries::Clauses::Join.new(
            keyword: 'LEFT JOIN',
            source: TestDatabase.source(list, alias_name: :l),
            conditions: []
          )
          aliased_rendering = Skyward::ORM::Queries::Rendering.new(adapter, TestDatabase.source(todo), [join])
          column = terms::Column.new(table: list, name: :id, qualified: true, alias_name: :l)
          negated = terms::Negation.new(conditions: [terms::Comparison.new(left: column, operator: '=', right: :bound)])

          assert_equal 'WHERE (NOT ("l"."id" = ?1) OR "l"."id" IS NULL)', aliased_rendering.where([negated])
        end

        it 'keeps the rows that matched none of its rows' do
          assert_equal 'WHERE (NOT ("lists"."id" = ?1) OR "lists"."id" IS NULL)', where(other.not)
        end

        it "leaves the starting table's columns as they are" do
          assert_equal 'WHERE NOT ("todos"."id" = ?1)', where(first.not)
        end
      end
    end
  end

  describe '#joins' do
    define_method(:joining) do |keyword, conditions|
      join = Skyward::ORM::Queries::Clauses::Join.new(keyword:, source: TestDatabase.source(list), conditions:)
      Skyward::ORM::Queries::Rendering.new(adapter, TestDatabase.source(todo), [join]).joins
    end

    it 'renders the keyword, table and condition' do
      shaped = terms.shapes(adapter, [todo[:list_id].eq(list[:id]).term]).first

      assert_equal ['JOIN "lists" ON "todos"."list_id" = "lists"."id"'], joining('JOIN', shaped)
    end

    it 'joins several conditions with AND' do
      shaped = terms.shapes(adapter, [list[:name].eq('Home').and(other).term]).first

      assert_equal ['JOIN "lists" ON "lists"."name" = ?1 AND "lists"."id" = ?2'], joining('JOIN', shaped)
    end

    it 'renders a cross join without a condition' do
      assert_equal ['CROSS JOIN "lists"'], joining('CROSS JOIN', [])
    end
  end

  describe '#having' do
    it 'is nothing without conditions' do
      assert_nil rendering.having([])
    end

    it 'joins conditions with AND' do
      assert_equal %(HAVING "todos"."due_on" < ?1 AND "todos"."done"), having(overdue.and(done))
    end

    it 'groups an or beside another condition in parentheses' do
      assert_equal 'HAVING ("todos"."done" OR "todos"."due_on" < ?1) AND "todos"."done"', having(done.or(overdue), done)
    end
  end

  describe '#from' do
    it 'writes FROM, joins, WHERE, GROUP BY, ORDER BY, LIMIT and OFFSET' do
      conditions = [terms::Comparison.new(left: todo[:done].term, operator: '=', right: :bound)]
      orders = [todo[:title].desc]
      given = plan.with(conditions:, orders:, groups: [todo[:list_id].term], limit: :bound, offset: :bound)
      sql = 'FROM "todos" WHERE "todos"."done" = ?1 GROUP BY "todos"."list_id" ' \
            'ORDER BY "todos"."title" DESC LIMIT ?2 OFFSET ?3'

      assert_equal sql, rendering.from(given)
    end
  end

  describe '#select' do
    it "writes each member, then the plan's clauses" do
      assert_equal 'SELECT "id" FROM "todos"', rendering.select(scalar_plan)
    end

    it 'names a member after the expression it reads' do
      given = scalar_plan.with(expressions: { id: terms::Raw.new(sql: '1') })

      assert_equal 'SELECT 1 AS "id" FROM "todos"', rendering.select(given)
    end

    it 'selects DISTINCT for a distinct plan' do
      assert_equal 'SELECT DISTINCT "id" FROM "todos"', rendering.select(scalar_plan.with(distinct: true))
    end

    it 'declares the queries of its WITH first, numbering their placeholders first' do
      bound = terms::Comparison.new(left: done.term, operator: '=', right: :bound)
      given = scalar_plan.with(ctes: [[:open, scalar_plan.with(conditions: [bound])]], conditions: [bound])

      assert_equal 'WITH "open" AS (SELECT "id" FROM "todos" WHERE "todos"."done" = ?1) ' \
                   'SELECT "id" FROM "todos" WHERE "todos"."done" = ?2',
                   rendering.select(given)
    end

    it 'writes the query a table reads inline, under its name' do
      source = Skyward::ORM::Queries::Derived.new(:ids, TablesFixtures::TodoId)
      given = scalar_plan.with(source: TestDatabase.source(source, definition: scalar_plan))

      assert_equal 'SELECT "id" FROM (SELECT "id" FROM "todos") AS "ids"',
                   Skyward::ORM::Queries::Rendering.new(adapter, TestDatabase.source(source), []).select(given)
    end

    describe 'with a decimal expression' do
      let(:source) { Skyward::ORM::Queries::Derived.new(:prices, TablesFixtures::ProductPrice) }
      let(:outer) { plan.with(source: TestDatabase.source(source), row: TablesFixtures::ProductPrice) }
      let(:outer_rendering) { Skyward::ORM::Queries::Rendering.new(adapter, outer.source, []) }
      let(:collated) { 'SELECT CAST(1 AS TEXT) COLLATE decimal AS "price" FROM "products"' }
      let(:decimal_plan) do
        plan.with(
          source: TestDatabase.source(product),
          row: TablesFixtures::ProductPrice,
          expressions: { price: terms::Raw.new(sql: '1') }
        )
      end

      it 'leaves it as it is in the outermost query' do
        assert_equal 'SELECT 1 AS "price" FROM "products"', products.select(decimal_plan)
      end

      it 'leaves a collated expression of another type as it is' do
        given = scalar_plan.with(expressions: { id: terms::Raw.new(sql: '1') })

        assert_equal 'SELECT 1 AS "id" FROM "todos"', rendering.select(given, collated: true)
      end

      it 'collates it for a query another one reads' do
        assert_equal collated, products.select(decimal_plan, collated: true)
      end

      it 'collates it for a query read inline' do
        given = outer.with(source: TestDatabase.source(source, definition: decimal_plan))

        assert_includes outer_rendering.select(given), "(#{collated}) AS \"prices\""
      end

      it 'collates it for a query a WITH declares' do
        assert_includes outer_rendering.select(outer.with(ctes: [[:prices, decimal_plan]])), "AS (#{collated})"
      end
    end
  end

  describe '#probe' do
    it 'selects the rows of a distinct plan' do
      assert_equal 'SELECT DISTINCT "id" FROM "todos"', rendering.probe(scalar_plan.with(distinct: true))
    end
    it 'counts for a having without a group, which has to be an aggregate query' do
      having = plan.with(having: [terms::Raw.new(sql: 'count(*) > 1')])

      assert_equal 'SELECT COUNT(*) FROM "todos" HAVING count(*) > 1', rendering.probe(having)
    end

    it 'selects 1 for a grouped having' do
      grouped = plan.with(groups: [terms::Raw.new(sql: 'done')], having: [terms::Raw.new(sql: 'count(*) > 1')])

      assert_equal 'SELECT 1 FROM "todos" GROUP BY done HAVING count(*) > 1', rendering.probe(grouped)
    end

    it 'selects 1 without a having' do
      assert_equal 'SELECT 1 FROM "todos"', rendering.probe(plan)
    end
  end

  describe '#count' do
    it 'counts the rows with COUNT(*)' do
      assert_equal 'SELECT COUNT(*) FROM "todos"', rendering.count(plan)
    end

    it 'counts distinct rows through a subquery' do
      assert_equal 'SELECT COUNT(*) FROM (SELECT DISTINCT "id" FROM "todos") AS "counted"',
                   rendering.count(scalar_plan.with(distinct: true))
    end

    it 'counts groups, a having or a page through a subquery' do
      clauses = [
        { groups: [terms::Raw.new(sql: 'done')] }, { having: [terms::Raw.new(sql: 'count(*) > 1')] },
        { limit: :bound }, { offset: :bound }
      ]

      assert(clauses.all? { |clause| rendering.count(plan.with(**clause)).end_with?(') AS "counted"') })
    end
  end
end
