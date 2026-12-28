# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/endpoints/endpoint_records'

module DeclaredFixtures
  Todo = Skyward.data do
    field :title, :string, description: 'What needs doing.'
  end

  class Todos < Skyward::API
    def index = nil

    def show(id:) = id

    def update(id:, body:) = [id, body]

    def filter(request:, done:, limit:, user:) = [request, done, limit, user]
  end
end

describe Skyward::API::Endpoints::Declared do
  include EndpointRecords

  declared = Skyward::API::Endpoints::Declared
  types = Skyward::Core::Types
  router = Skyward::API::Routing::Router
  words = Object.new.extend(types::Words)
  answers = Skyward::API::Endpoints::Answers::NAMED
  todo = types.read(DeclaredFixtures::Todo)
  id = router::Keyword.new(name: :id, source: :path, type: types.read(:string), field: nil)

  def endpoint(to, api: DeclaredFixtures::Todos.new, **) = super

  define_method(:signature) { |to = :index, **options| declared.signature(endpoint(to, **options)) }

  define_method(:provider) do |name, value|
    router::Provider.new(
      name:,
      callable: -> {},
      value: value&.map { |type| RBS::Parser.parse_type(type) },
      responses: [],
      serializer: Skyward::API::Serializer.new([], label: '')
    )
  end

  define_method(:update) do |verb, body|
    endpoint(:update, verb:, keywords: [id, keyword(:body, :body, body)], returns: [answers.fetch(:no_content)])
  end

  def declarations(classes, endpoints = [], providers: {})
    Skyward::API::Endpoints::Declared.declarations(classes, endpoints:, providers:)
  end

  def bodies(...) = declarations(...).to_h { |declaration| [declaration.klass, declaration.body] }

  describe '.declarations' do
    it 'writes each method of a class once, with the types of its routes' do
      index = endpoint(:index, returns: [types.read([DeclaredFixtures::Todo])])
      shown = endpoint(:show, keywords: [id], returns: [todo])
      written = declarations([DeclaredFixtures::Todos], [index, shown, index])

      assert_equal(
        [
          Skyward::Core::Signatures::Declaration.new(
            klass: DeclaredFixtures::Todos,
            body: [
              'def index: () -> ::Array[::DeclaredFixtures::Todo]',
              'def show: (id: ::String) -> ::DeclaredFixtures::Todo'
            ]
          )
        ],
        written
      )
    end

    it 'overloads a method whose routes have different types' do
      assert_equal(
        ['def update: (id: ::String, body: ::DeclaredFixtures::Todo) -> ::Skyward::API::Responses::NoContent | ' \
         '(id: ::String, body: ::DeclaredFixtures::Todo::partial) -> ::Skyward::API::Responses::NoContent'],
        bodies(
          [DeclaredFixtures::Todos], [update('PUT', todo), update('PATCH', DeclaredFixtures::Todo.partial)]
        ).fetch(DeclaredFixtures::Todos)
      )
    end

    it 'writes a method on the class that defines it, and nothing on a class or a parent that defines none' do
      parent = Class.new(DeclaredFixtures::Todos)
      child = Class.new(parent) { def show(id:) = id }
      api = child.new
      mounted = [endpoint(:index, api:, returns: [todo]), endpoint(:show, api:, keywords: [id], returns: [todo])]

      assert_equal(
        {
          parent => [],
          DeclaredFixtures::Todos => ['def index: () -> ::DeclaredFixtures::Todo'],
          child => ['def show: (id: ::String) -> ::DeclaredFixtures::Todo']
        },
        bodies([DeclaredFixtures::Todos, parent, child], mounted)
      )
    end

    describe 'a class that is not mounted' do
      filters = Skyward.data { field :limit, :integer, description: 'How many to return.', default: 50 }
      let(:drafts) do
        Class.new(Skyward::API) do
          post '/:id', query: filters, body: DeclaredFixtures::Todo, returns: :no_content
          def create(id:, limit:, body:, request:) = (no_content if id && limit && body && request)
        end
      end

      it "types its methods from its routes' paths, queries and bodies" do
        assert_equal(
          {
            drafts => [
              'def create: (id: ::String, limit: ::Integer, body: ::DeclaredFixtures::Todo, ' \
              'request: ::Skyward::API::Request) -> ::Skyward::API::Responses::NoContent'
            ]
          },
          bodies([drafts])
        )
      end

      it 'types a provided keyword as its provider does, and one only its mount could fill as untyped' do
        api = Class.new(Skyward::API) do
          get '/', returns: :no_content
          def index(user:, tenant_id:) = (no_content if user && tenant_id)
        end

        assert_equal(
          { api => ['def index: (user: ::Integer, tenant_id: untyped) -> ::Skyward::API::Responses::NoContent'] },
          bodies([api], providers: { user: provider(:user, ['::Integer']) })
        )
      end

      it "leaves a method another class's mount fills typed by that mount" do
        parent = Class.new(Skyward::API) do
          get '/', returns: :no_content
          def index(tenant_id:) = (no_content if tenant_id)
        end
        child = Class.new(parent)
        tenant = router::Keyword.new(name: :tenant_id, source: :path, type: types.read(:string), field: nil)
        mounted = endpoint(:index, api: child.new, keywords: [tenant], returns: [answers.fetch(:no_content)])

        assert_equal(
          { parent => ['def index: (tenant_id: ::String) -> ::Skyward::API::Responses::NoContent'], child => [] },
          bodies([parent, child], [mounted])
        )
      end
    end
  end

  describe '.signature' do
    it "types each keyword in the method's order, a provided one as its provider's value and request: as the request" do
      keywords = [query(:limit, :integer), query(:done, words.nullable(:boolean))]

      assert_equal(
        '(request: Skyward::API::Request, done: bool?, limit: Integer, user: DeclaredFixtures::Todo | nil) -> untyped',
        signature(
          :filter,
          keywords:,
          providers: [provider(:user, ['::DeclaredFixtures::Todo', 'nil'])],
          returns: [types.read(:untyped)]
        )
      )
    end

    it 'types a keyword whose provider has no type as untyped, and one whose provider returns only responses as bot' do
      written = [nil, []].map { |value| signature(:show, providers: [provider(:id, value)], returns: [todo]) }

      assert_equal ['(id: untyped) -> DeclaredFixtures::Todo', '(id: bot) -> DeclaredFixtures::Todo'], written
    end

    it 'writes each response, streams and Rack triples included' do
      returns = [
        router::Created.new(type: todo),
        router::Events.new(type: todo),
        *answers.values_at(:stream_bytes, :conflict, :rack)
      ]

      assert_equal(
        [
          '() -> Skyward::API::Responses::Created[DeclaredFixtures::Todo]',
          '() -> Skyward::API::Responses::Events[DeclaredFixtures::Todo]',
          '() -> Skyward::API::Responses::Bytes',
          '() -> Skyward::API::Responses::Conflict',
          '() -> Skyward::API::rack'
        ],
        returns.map { |member| signature(returns: [member]) }
      )
    end

    it 'joins several responses in parentheses' do
      assert_equal '() -> (DeclaredFixtures::Todo | Skyward::API::Responses::NotFound)',
                   signature(returns: [todo, answers.fetch(:not_found)])
    end

    it 'puts a lone union or enum in parentheses, without which RBS reads its second member as an overload' do
      written = [words.any_of(:string, :integer), words.enum(:low, :high)].map { |type| signature(returns: [type]) }

      assert_equal(
        ['() -> (String | Integer)', '() -> (:low | :high)'],
        written.map { |text| RBS::Parser.parse_method_type(text).to_s }
      )
    end
  end
end
