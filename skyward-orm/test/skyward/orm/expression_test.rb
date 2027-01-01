# frozen_string_literal: true

require 'test_helper'
require_relative '../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Expression do
  todo = TablesFixtures::Todo
  terms = Skyward::ORM::Queries::Terms
  today = Date.new(2026, 10, 18)

  let(:due_on) { todo[:due_on] }
  let(:done) { todo[:done] }
  let(:late) { due_on.lt(today) }

  describe '#initialize' do
    it 'is frozen' do
      assert_predicate due_on, :frozen?
    end
  end

  { lt: '<', lte: '<=', gt: '>', gte: '>=' }.each do |name, operator|
    describe "##{name}" do
      it "compares with #{operator}" do
        assert_equal terms.compare(due_on.term, operator, today), due_on.public_send(name, today).term
      end
    end
  end

  describe '#eq' do
    it 'is one condition for one value' do
      assert_equal terms.match(due_on.term, today), [due_on.eq(today).term]
    end

    it 'joins both ends of a range' do
      range = today..(today + 1)

      assert_equal terms::Conjunction.new(conditions: terms.match(due_on.term, range)), due_on.eq(range).term
    end
  end

  describe '#and' do
    it 'joins the conditions of both sides into one list' do
      first, second, third = [1, 2, 3].map { |id| todo[:id].eq(id) }

      assert_equal terms::Conjunction.new(conditions: [first, second, third].map(&:term)),
                   first.and(second.and(third)).term
    end
  end

  describe '#or' do
    it 'keeps the conditions of each side together' do
      assert_equal terms::Disjunction.new(left: [done.term, late.term], right: [late.term, done.term]),
                   done.and(late).or(late.and(done)).term
    end
  end

  describe '#not' do
    it 'negates its conditions together' do
      assert_equal terms::Negation.new(conditions: [done.term, late.term]), done.and(late).not.term
    end
  end

  describe '#count' do
    it 'is an aggregate over its term' do
      assert_equal terms::Aggregate.new(function: :count, term: due_on.term), due_on.count.term
    end
  end

  describe '#sum' do
    it 'is an aggregate over its term' do
      assert_equal terms::Aggregate.new(function: :sum, term: TablesFixtures::Product[:price].term),
                   TablesFixtures::Product[:price].sum.term
    end
  end

  describe '#min' do
    it 'is an aggregate over its term' do
      assert_equal terms::Aggregate.new(function: :min, term: due_on.term), due_on.min.term
    end
  end

  describe '#max' do
    it 'is an aggregate over its term' do
      assert_equal terms::Aggregate.new(function: :max, term: due_on.term), due_on.max.term
    end
  end

  describe '#desc' do
    it 'orders by it, descending' do
      assert_equal terms::Ordering.new(term: due_on.term, direction: :desc), due_on.desc
    end
  end

  describe '#conditions' do
    it 'is the conditions of its term' do
      assert_equal [done.term], done.conditions
    end
  end
end
