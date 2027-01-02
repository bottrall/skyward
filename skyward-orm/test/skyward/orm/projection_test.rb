# frozen_string_literal: true

require 'test_helper'
require_relative '../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Projection do
  todo = TablesFixtures::Todo
  title = TablesFixtures::TodoTitle

  let(:projection) { Skyward::ORM::Query.new(TestDatabase.source(todo), Skyward::ORM::Connection::Session.new).select(title) }

  describe '#as' do
    it 'names the query as a table' do
      named = projection.as(:titles)

      source = named.source

      assert_equal [:titles, title, projection.plan], [source.table.table_name, source.table.row, source.definition]
    end
  end
end
