# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/insertions/insertions_fixtures'

describe Skyward::ORM::Writes::BulkInsertion do
  todo = TablesFixtures::Todo
  title = TablesFixtures::TodoTitle
  both = [{ list_id: 1, title: 'Buy milk' }, { list_id: 1, title: 'Buy eggs' }]
  include InsertionsFixtures

  def bulk_insertion(table, rows) = Skyward::ORM::Writes::BulkInsertion.new(table, rows, session:)

  describe '#initialize' do
    it 'is frozen' do
      assert_predicate bulk_insertion(todo, []), :frozen?
    end
  end

  describe '#on_conflict_do_nothing' do
    it "refuses a column the table doesn't have" do
      assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo has no column titel. Did you mean title?') do
        bulk_insertion(todo, both).on_conflict_do_nothing(:titel)
      end
    end
  end

  describe '#on_conflict_do_update' do
    it 'refuses no columns to set' do
      assert_raises(ArgumentError) { bulk_insertion(todo, both).on_conflict_do_update(:title, set: []) }
    end
  end

  describe '#returning' do
    it "refuses a row class with a field the table doesn't have" do
      assert_raises_with_message(ArgumentError, 'TablesFixtures::Todo has no column open.') do
        bulk_insertion(todo, both).returning(TablesFixtures::OpenCount)
      end
    end

    it 'runs nothing until run' do
      assert_empty(traced { bulk_insertion(todo, both).returning(todo) })
    end
  end

  describe '#run' do
    it 'returns 0 for no rows, without touching the database' do
      inserted = nil
      statements = traced { inserted = bulk_insertion(todo, []).run }

      assert_equal [0, []], [inserted, statements]
    end

    it 'refuses a row its insert would refuse before any SQL runs' do
      statements = traced do
        bulk_insertion(todo, [*both, { list_id: 1 }]).run
      rescue ArgumentError
        nil
      end

      assert_empty statements
    end

    it 'refuses a value for a column the database generates before any SQL runs' do
      statements = traced do
        bulk_insertion(TablesFixtures::Searched, [{ title: 'Milk', search: 'milk' }]).run
      rescue ArgumentError
        nil
      end

      assert_empty statements
    end

    it "inserts each row with the database's defaults, and returns how many rows it inserted" do
      inserted = bulk_insertion(todo, both).run

      assert_equal [2, [milk, milk.with(id: 2, title: 'Buy eggs')]], [inserted, rows(todo)]
    end

    it 'runs one INSERT, returning nothing' do
      assert_equal(
        [empty.shown(
          %(INSERT INTO "todos" ("list_id", "title") VALUES (?, ?), (?, ?)),
          [1, 'Buy milk', 1, 'Buy eggs']
        )],
        traced { bulk_insertion(todo, both).run }
      )
    end

    it "returns a violation, with the database's message" do
      assert_equal violation, bulk_insertion(todo, [{ list_id: 9, title: 'Buy eggs' }]).run
    end

    it 'inserts no row when any row breaks a constraint' do
      bulk_insertion(todo, [{ list_id: 1, title: 'Buy eggs' }, { list_id: 9, title: 'Buy rice' }]).run

      assert_equal 0, rows(todo).size
    end

    describe 'returning a row class' do
      it 'returns no rows for no rows, without touching the database' do
        inserted = nil
        statements = traced { inserted = bulk_insertion(todo, []).returning(title).run }

        assert_equal [[], []], [inserted, statements]
      end

      it 'returns the rows it inserted, returning only their members' do
        inserted = nil
        statements = traced { inserted = bulk_insertion(todo, both).returning(title).run }

        assert_equal [[title.new(id: 1, title: 'Buy milk'), title.new(id: 2, title: 'Buy eggs')],
                      'RETURNING "id", "title"'],
                     [inserted.sort_by(&:id), statements.dig(0, 0)[/RETURNING.*/]]
      end

      it 'returns its table class when given no row class' do
        assert_equal [milk, milk.with(id: 2, title: 'Buy eggs')], bulk_insertion(todo, both).returning.run.sort_by(&:id)
      end

      it "returns a violation, with the database's message" do
        assert_equal violation, bulk_insertion(todo, [{ list_id: 9, title: 'Buy eggs' }]).returning(title).run
      end
    end

    describe 'with a conflict' do
      let(:upserting) do
        bulk_insertion(todo, both.map { |row| { **row, done: true } }).on_conflict_do_update(:title, set: [:done])
      end

      before { insertion(todo, list_id: 1, title: 'Buy milk').run }

      it 'inserts only the rows that conflict with none, returning how many' do
        assert_equal [1, [['Buy milk', false], ['Buy eggs', false]]],
                     [bulk_insertion(todo, both).on_conflict_do_nothing(:title).run, titles]
      end

      it 'returns only the rows it inserted as the row class' do
        assert_equal ['Buy eggs'],
                     bulk_insertion(todo, both).on_conflict_do_nothing(:title).returning(title).run.map(&:title)
      end

      it 'updates the rows that conflict and inserts the rest, returning how many it did either to' do
        assert_equal [2, [['Buy milk', true], ['Buy eggs', true]]], [upserting.run, titles]
      end

      it 'returns the rows it updated and inserted as the row class' do
        assert_equal ['Buy eggs', 'Buy milk'], upserting.returning(title).run.map(&:title).sort
      end
    end

    describe 'with the check on' do
      let(:check) { true }

      it 'checks its table class before inserting' do
        assert_raises(Skyward::ORM::SchemaMismatch) { bulk_insertion(notes, [{ id: 1 }]).run }
      end

      it "checks and inserts a table class with a column the database generates, which it doesn't require" do
        searched = TablesFixtures::Searched

        assert_equal [2, ['buy milk', 'buy eggs']],
                     [bulk_insertion(searched, [{ title: 'Buy Milk' }, { title: 'Buy Eggs' }]).run,
                      rows(searched).map(&:search)]
      end
    end
  end

  describe '#run!' do
    it 'raises the violation run returns' do
      assert_raises_with_violation(violation) { bulk_insertion(todo, [{ list_id: 9, title: 'Buy eggs' }]).run! }
    end

    it 'returns how many rows it inserted' do
      assert_equal 2, bulk_insertion(todo, both).run!
    end
  end
end
