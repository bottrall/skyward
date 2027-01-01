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

  define_method(:shape) { |term| terms.shape(adapter, term) }

  define_method(:bound) do |left, operator|
    terms::Comparison.new(left:, operator:, right: :bound)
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
      price = product[:price].term

      assert_equal [bound(price, '>'), ['9.0']], shape(terms.compare(price, '>', BigDecimal(9)))
    end

    it 'compares an expression with a BigDecimal as decimals' do
      assert_equal [bound(terms::Decimal.new(term: shape(lowered).first), '>'), ['MILK', '9.0']],
                   shape(terms.compare(lowered, '>', BigDecimal(9)))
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

  describe '.conditions' do
    it "refuses a column that isn't a boolean" do
      assert_raises_with_message(
        ArgumentError,
        "TablesFixtures::Todo.due_on isn't a condition. Compare it with a value, such as with eq"
      ) do
        terms.conditions(due_on)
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
    end

    it 'binds the values inside IS NULL' do
      assert_equal [terms::Null.new(term: shape(lowered).first), ['MILK']], shape(terms::Null.new(term: lowered))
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
