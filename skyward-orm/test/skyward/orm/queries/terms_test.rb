# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Queries::Terms do
  terms = Skyward::ORM::Queries::Terms
  todo = TablesFixtures::Todo
  product = TablesFixtures::Product
  today = Date.new(2026, 10, 18)

  let(:adapter) { Skyward::ORM::Adapters::SQLite }
  let(:due_on) { todo[:due_on].term }
  let(:id) { todo[:id].term }
  let(:lowered) { Skyward.fragment('lower(?)', 'MILK').term }
  let(:price) { product[:price].term }

  define_method(:shape) { |term| terms.shape(adapter, term) }

  define_method(:bound) do |left, operator|
    terms::Comparison.new(left:, operator:, right: :bound)
  end

  describe Skyward::ORM::Queries::Terms::Bindings do
    value = Skyward::ORM::Queries::Terms::Value.new(column: Skyward::ORM::Queries::Terms::UNTYPED, value: 1)

    it 'gives each occurrence its own slot, in order' do
      bindings = Skyward::ORM::Queries::Terms::Bindings.new(adapter, grouped: [])
      slots = Array.new(2) { bindings.slot(value) }

      assert_equal [[terms::Bound.new(index: 1), terms::Bound.new(index: 2)], [1, 1]], [slots, bindings.values]
    end

    it 'shares only the terms it was given' do
      bindings = Skyward::ORM::Queries::Terms::Bindings.new(adapter, grouped: [id])
      bindings.share(due_on, due_on)

      assert_nil bindings.shared(due_on)
    end
  end

  describe '.fragment' do
    it 'refuses an Array value, naming its position' do
      assert_raises_with_message(
        ArgumentError,
        'An SQL condition binds one value to each ?, but value 2 is an Array'
      ) do
        terms.fragment('? IN (?)', [todo[:id], [1, 2]])
      end
    end

    it 'holds the term of each expression, and binds the other values' do
      fragment = terms.fragment('coalesce(?, ?)', [todo[:due_on], today])

      assert_equal [terms::Fragment.new(sql: 'coalesce(?, ?)', terms: [due_on, :bound]), ['2026-10-18']],
                   shape(fragment)
    end
  end

  describe '.compare' do
    it 'compares with another expression' do
      created_at = todo[:created_at]

      assert_equal terms::Comparison.new(left: due_on, operator: '<', right: created_at.term),
                   terms.compare(due_on, '<', created_at)
    end

    [nil, [today], today..].each do |value|
      it "refuses #{value.class}" do
        assert_raises_with_message(
          ArgumentError,
          "TablesFixtures::Todo.due_on can't be compared with #{value.inspect}, only with one value. " \
          'Match nil, an Array or a range with eq'
        ) do
          terms.compare(due_on, '<', value)
        end
      end
    end

    it "refuses a value its column's type doesn't take" do
      assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo.due_on is Date?, not "today" (String)') do
        terms.compare(due_on, '<', 'today')
      end
    end

    it 'refuses a Hash for an expression with no column' do
      assert_raises_with_message(
        ArgumentError,
        'An expression compares with single values, not {} (Hash)'
      ) do
        terms.compare(lowered, '<', {})
      end
    end

    it "binds a value as its column's type" do
      assert_equal [bound(price, '>'), ['9.0']], shape(terms.compare(price, '>', BigDecimal(9)))
    end

    it 'compares an expression with a BigDecimal as decimals' do
      assert_equal [bound(terms::Decimal.new(term: shape(lowered).first), '>'), ['MILK', '9.0']],
                   shape(terms.compare(lowered, '>', BigDecimal(9)))
    end

    it 'compares a decimal aggregate with an Integer as a decimal, without another decimal wrapper' do
      summed = terms.aggregate(:sum, price)

      assert_equal [bound(summed, '>'), ['9.0']], shape(terms.compare(summed, '>', 9))
    end

    it 'compares a count with a BigDecimal as a decimal' do
      counted = terms.aggregate(:count, id)

      assert_equal [bound(terms::Decimal.new(term: counted), '>'), ['9.0']],
                   shape(terms.compare(counted, '>', BigDecimal(9)))
    end
  end

  describe '.equal' do
    it 'compares with another expression' do
      assert_equal [terms::Comparison.new(left: due_on, operator: '=', right: lowered)],
                   terms.equal(due_on, Skyward::ORM::Expression.new(lowered))
    end

    it "refuses a value its column's type doesn't take" do
      assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo.due_on is Date?, not "today" (String)') do
        terms.equal(due_on, [today, 'today'])
      end
    end

    it 'refuses an Array in an Array for an expression with no column' do
      assert_raises_with_message(
        ArgumentError,
        'An expression compares with single values, not [1] (Array)'
      ) do
        terms.equal(lowered, [[1]])
      end
    end

    it "takes nil for a column that can't be NULL, since a left join can leave it so" do
      assert_equal [[terms::Null.new(term: id)], [terms::InList.new(term: id, values: [1], null: true)]],
                   [terms.equal(id, nil), terms.equal(id, [1, nil])]
    end

    it 'binds every value as a decimal when one is a BigDecimal' do
      shape, binds = shape(terms.equal(lowered, [1, BigDecimal('2.5')]).first)

      assert_equal [terms::Decimal, ['MILK', '1.0', '2.5']], [shape.term.class, binds]
    end
  end

  describe '.match' do
    it 'matches nil to NULL' do
      assert_equal [terms::Null.new(term: due_on)], terms.match(due_on, nil)
    end

    it 'matches an Array to any of its values, or NULL when it holds nil' do
      assert_equal [terms::InList.new(term: due_on, values: [today], null: true)], terms.match(due_on, [nil, today])
    end

    it 'refuses a range with neither end' do
      assert_raises_with_message(
        ArgumentError,
        "An expression can't match nil..nil, a range with neither end"
      ) do
        terms.match(lowered, nil..nil)
      end
    end

    {
      'a..b' => [today..(today + 1), %w[>= <=]],
      'a...b' => [today...(today + 1), %w[>= <]],
      '..b' => [..today, %w[<=]],
      '...b' => [...today, %w[<]],
      'a..' => [today.., %w[>=]]
    }.each do |written, (range, operators)|
      it "matches #{written} with #{operators.join(' and ')}" do
        assert_equal(
          operators.map { |operator| bound(due_on, operator) },
          terms.match(due_on, range).map { |term| shape(term).first }
        )
      end
    end

    it 'compares with any other value' do
      assert_equal([bound(due_on, '=')], terms.match(due_on, today).map { |term| shape(term).first })
    end
  end

  describe '.aggregate' do
    it 'refuses an aggregate over another aggregate' do
      assert_raises_with_message(
        ArgumentError,
        "An aggregate can't contain another aggregate, so it can't sum it"
      ) do
        terms.aggregate(:sum, terms.aggregate(:count, due_on))
      end
    end

    it "refuses a sum of a column that isn't a number" do
      assert_raises_with_message(
        ArgumentError,
        "TablesFixtures::Todo.due_on is date, which sum can't add"
      ) do
        terms.aggregate(:sum, due_on)
      end
    end

    it 'builds an aggregate over the term' do
      assert_equal terms::Aggregate.new(function: :min, term: due_on), terms.aggregate(:min, due_on)
    end

    it 'takes a sum of a numeric column' do
      assert_equal terms::Aggregate.new(function: :sum, term: price), terms.aggregate(:sum, price)
    end
  end

  describe '.conditions' do
    it "refuses a column that isn't a boolean" do
      assert_raises_with_message(
        ArgumentError,
        "TablesFixtures::Todo.due_on isn't a condition. Compare it with a value, such as with eq"
      ) do
        terms.conditions(due_on)
      end
    end

    it 'refuses an aggregate on its own' do
      assert_raises_with_message(
        ArgumentError,
        "An expression isn't a condition. Compare it with a value, such as with eq"
      ) do
        terms.conditions(terms.aggregate(:count, id))
      end
    end

    it 'is the conditions of a conjunction' do
      first, second = [1, 2].map { |id| todo[:id].eq(id) }

      assert_equal [first.term, second.term], terms.conditions(first.and(second).term)
    end

    it 'takes an untyped column' do
      untyped = TablesFixtures::Typed[:untyped].term

      assert_equal [untyped], terms.conditions(untyped)
    end

    it 'takes any other term' do
      assert_equal [lowered], terms.conditions(lowered)
    end
  end

  describe '.shapes' do
    it 'returns no terms as they are' do
      none = []

      assert_same none, terms.shapes(adapter, none).first
    end

    it 'is the shape of each term, and the values of them all in order' do
      first, second = [1, 2].map { |id| todo[:id].eq(id).term }

      assert_equal [[bound(id, '='), bound(id, '=')], [1, 2]], terms.shapes(adapter, [first, second])
    end
  end

  describe '.shape' do
    it 'binds the values of both sides of a comparison, in order' do
      compared = terms.compare(lowered, '<', Skyward.fragment('upper(?)', 'eggs'))

      assert_equal %w[MILK eggs], shape(compared).last
    end

    describe 'of an Array match' do
      it 'binds its values once without nil' do
        assert_equal %w[MILK a b], shape(terms.match(lowered, %w[a b]).first).last
      end

      it 'binds its values twice with nil' do
        assert_equal %w[MILK a MILK], shape(terms.match(lowered, ['a', nil]).first).last
      end

      it 'binds its values once for only nil' do
        assert_equal %w[MILK], shape(terms.match(lowered, [nil]).first).last
      end

      it 'binds nothing for an empty Array' do
        assert_empty shape(terms.match(lowered, []).first).last
      end

      it 'binds numbered values into a shared list' do
        bindings = Skyward::ORM::Queries::Terms::Bindings.new(adapter, grouped: [])
        shaped, binds = terms.shape(adapter, terms.match(lowered, %w[a b]).first, bindings:)
        inner = terms::Fragment.new(sql: 'lower(?)', terms: [terms::Bound.new(index: 1)])
        values = [terms::Bound.new(index: 2), terms::Bound.new(index: 3)]

        assert_equal [terms::InList.new(term: inner, values:, null: false), [], %w[MILK a b]],
                     [shaped, binds, bindings.values]
      end

      it 'binds a numbered value when the Array is only nil' do
        bindings = Skyward::ORM::Queries::Terms::Bindings.new(adapter, grouped: [])
        shaped, binds = terms.shape(adapter, terms.match(lowered, [nil]).first, bindings:)
        inner = terms::Fragment.new(sql: 'lower(?)', terms: [terms::Bound.new(index: 1)])

        assert_equal [terms::InList.new(term: inner, values: [], null: true), [], ['MILK']],
                     [shaped, binds, bindings.values]
      end

      it 'shapes an empty Array match without a binding when bindings are used' do
        bindings = Skyward::ORM::Queries::Terms::Bindings.new(adapter, grouped: [])
        shaped, binds = terms.shape(adapter, terms.match(lowered, []).first, bindings:)

        assert_equal [terms::InList.new(term: shape(lowered).first, values: [], null: false), [], []],
                     [shaped, binds, bindings.values]
      end
    end

    it 'binds the values inside IS NULL' do
      assert_equal [terms::Null.new(term: shape(lowered).first), ['MILK']], shape(terms::Null.new(term: lowered))
    end

    it 'binds the values inside an aggregate' do
      aggregated = terms.aggregate(:sum, lowered)

      assert_equal [terms::Aggregate.new(function: :sum, term: shape(lowered).first), ['MILK']], shape(aggregated)
    end

    it 'binds the values inside a negation' do
      assert_equal [terms::Negation.new(conditions: [shape(lowered).first]), ['MILK']],
                   shape(terms::Negation.new(conditions: [lowered]))
    end

    it 'binds the values on both sides of an or, in order' do
      either = terms::Disjunction.new(left: [lowered], right: [todo[:id].eq(1).term])

      assert_equal ['MILK', 1], shape(either).last
    end

    it 'leaves a column as it is' do
      assert_equal [due_on, []], shape(due_on)
    end

    it 'binds a value by a numbered slot when given bindings' do
      bindings = Skyward::ORM::Queries::Terms::Bindings.new(adapter, grouped: [])
      compared = terms.compare(id, '=', 1)
      shaped, binds = terms.shape(adapter, compared, bindings:)

      assert_equal [terms::Comparison.new(left: id, operator: '=', right: terms::Bound.new(index: 1)), [], [1]],
                   [shaped, binds, bindings.values]
    end

    it 'reuses a shaped term it was given to share' do
      grouped = terms.match(lowered, %w[a b]).first
      bindings = Skyward::ORM::Queries::Terms::Bindings.new(adapter, grouped: [grouped])
      first, = terms.shape(adapter, grouped, bindings:)
      second, = terms.shape(adapter, grouped, bindings:)

      assert_equal [first, first, %w[MILK a b]], [second, bindings.shared(grouped), bindings.values]
    end
  end

  describe '.order_shapes' do
    it 'returns orders of only columns as they are' do
      orders = [todo[:title].desc, todo[:due_on].desc]

      assert_same orders, terms.order_shapes(adapter, orders).first
    end

    it 'is the shape of each order, and the values of them all in order' do
      orders = [terms::Ordering.new(term: lowered, direction: :desc), todo[:due_on].desc]

      assert_equal [[orders.first.with(term: shape(lowered).first), orders.last], ['MILK']],
                   terms.order_shapes(adapter, orders)
    end
  end

  describe '.column' do
    it "is the table class's column" do
      assert_equal todo.schema.columns.fetch(:due_on), terms.column(due_on)
    end
  end

  describe '.decimal?' do
    it 'is true for a decimal column' do
      assert terms.decimal?(price)
    end

    it 'is false for another column' do
      refute terms.decimal?(id)
    end

    it 'is true for a decimal comparison wrapper' do
      assert terms.decimal?(terms::Decimal.new(term: due_on))
    end

    it 'is true for the aggregates that return a decimal' do
      aggregates = %i[sum min max].map { |function| terms.aggregate(function, price) }

      assert_equal([true, true, true], aggregates.map { |term| terms.decimal?(term) })
    end

    it 'is false for count, even of a decimal column' do
      refute terms.decimal?(terms.aggregate(:count, price))
    end

    it 'is false for an aggregate of an expression whose type is unknown' do
      refute terms.decimal?(terms.aggregate(:sum, lowered))
    end
  end

  describe '.among?' do
    it 'finds a table class by the name of its table, which a reloaded class keeps' do
      reloaded = Class.new(Skyward::ORM::Record) { table :todos }

      assert_equal([true, false], [reloaded, TablesFixtures::List].map { |table| terms.among?([todo], table) })
    end
  end

  describe '.column_terms' do
    list = TablesFixtures::List

    it 'is a column itself' do
      assert_equal [id], terms.column_terms(id)
    end

    it 'is the columns on both sides of a comparison' do
      compared = todo[:id].eq(list[:id]).term

      assert_equal [id, list[:id].term], terms.column_terms(compared)
    end

    it 'is the columns inside IS NULL, an IN list or a decimal comparison' do
      wrapped = [todo[:due_on].eq(nil).term, todo[:id].eq([1, 2]).term, product[:price].gt(BigDecimal(9)).term]

      assert_equal([[due_on], [id], [product[:price].term]], wrapped.map { |term| terms.column_terms(term) })
    end

    it 'is the columns inside a fragment' do
      fragment = Skyward.fragment('coalesce(?, ?)', todo[:id], list[:id]).term

      assert_equal [id, list[:id].term], terms.column_terms(fragment)
    end

    it 'is the columns inside a negation or conjunction' do
      negated = terms::Negation.new(conditions: [todo[:done].eq(true).term])
      conjunction = terms::Conjunction.new(conditions: [todo[:id].eq(1).term, list[:id].eq(1).term])

      assert_equal(
        [[todo[:done].term], [id, list[:id].term]],
        [negated, conjunction].map { |term| terms.column_terms(term) }
      )
    end

    it 'is the columns on both sides of a disjunction' do
      either = terms::Disjunction.new(left: [todo[:id].eq(1).term], right: [list[:name].eq('Home').term])

      assert_equal [id, list[:name].term], terms.column_terms(either)
    end

    it 'is nothing for raw SQL and a bound value' do
      leaves = [terms::Raw.new(sql: '1'), :bound]

      assert_equal([[], []], leaves.map { |term| terms.column_terms(term) })
    end
  end
end
