# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Queries::Starting do
  todo = TablesFixtures::Todo
  list = TablesFixtures::List
  title = TablesFixtures::TodoTitle
  let(:empty) { TestDatabase.empty }

  let(:connection) do
    types = empty.adapter
    integer, date, bool, time = %i[integer date boolean time].map { |type| types.sql_type(TestDatabase.column(type)) }
    empty.connect.tap do |connection|
      connection.execute(
        "CREATE TABLE todos (id #{integer} PRIMARY KEY, list_id #{integer}, title TEXT, priority TEXT, " \
        "due_on #{date}, done #{bool}, created_at #{time})"
      )
      connection.execute(
        "INSERT INTO todos VALUES (1, 1, 'Buy milk', 'normal', NULL, #{types.encode(false)}, '2026-10-18 09:30:00')"
      )
    end
  end

  let(:session) do
    Skyward::ORM::Connection::Session.new.tap do |session|
      session.connect(
        Skyward::ORM::Database.new(
          empty.adapter,
          Skyward::ORM::Connection::Pool.new(1, -> { connection }),
          empty.adapter.tables(connection),
          check: false
        )
      )
    end
  end

  let(:table) do
    starting = Class.new do
      include Skyward::ORM::Queries::Starting

      attr_reader :all

      def initialize(all) = @all = all
    end
    starting.new(Skyward::ORM::Query.new(TestDatabase.source(todo), session))
  end

  it 'starts each clause from all rows' do
    all = table.all
    named = all.select(title).as(:titles)
    queries = [
      all.where(done: false), all.exclude(done: false), all.order(:title), all.select(title),
      all.join(list, list_id: :id), all.left_join(list, list_id: :id), all.cross_join(list), all.with(named)
    ]

    assert_equal queries.map(&:to_sql),
                 [
                   table.where(done: false).to_sql, table.exclude(done: false).to_sql,
                   table.order(:title).to_sql, table.select(title).to_sql,
                   table.join(list, list_id: :id).to_sql, table.left_join(list, list_id: :id).to_sql,
                   table.cross_join(list).to_sql, table.with(named).to_sql
                 ]
  end

  it 'finds a row' do
    assert_equal 'Buy milk', table.find_by(done: false).title
  end
end
