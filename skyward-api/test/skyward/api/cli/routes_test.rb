# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/endpoints/endpoint_records'

RoutesFixtures = Module.new

class RoutesFixtures::Todos < Skyward::API
  def index = []

  def destroy(id:) = id.empty? ? not_found : no_content
end

describe Skyward::API::CLI::Routes do
  include EndpointRecords

  describe '.table' do
    it 'prints nothing for no endpoints' do
      assert_equal '', Skyward::API::CLI::Routes.table([])
    end

    it 'prints a line per endpoint, in order, with each column as wide as its widest entry and then two spaces' do
      api = RoutesFixtures::Todos.new
      types = Skyward::Core::Types
      answers = Skyward::API::Endpoints::Answers::RESPONSES
      endpoints = [
        endpoint(:index, api:, path: ['', 'todos'], returns: [types.read([:string])]),
        endpoint(
          :destroy,
          api:,
          verb: 'DELETE',
          path: ['', 'todos', :id],
          keywords: [keyword(:id, :path, types.read(:string))],
          returns: answers.values_at(:no_content, :not_found)
        )
      ]

      assert_equal <<~TEXT, Skyward::API::CLI::Routes.table(endpoints)
        GET     /todos      RoutesFixtures::Todos#index    () -> Array[String]
        DELETE  /todos/:id  RoutesFixtures::Todos#destroy  (id: String) -> (Responses::NoContent | Responses::NotFound)
      TEXT
    end
  end
end
