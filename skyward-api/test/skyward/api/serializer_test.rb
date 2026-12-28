# frozen_string_literal: true

require 'stringio'
require 'test_helper'

module SerializerFixtures
  Todo = Skyward.data do
    field :title, :string, description: 'What needs doing.'
  end
end

describe Skyward::API::Serializer do
  types = Skyward::Core::Types
  router = Skyward::API::Routing::Router
  responses = Skyward::API::Responses
  todo = types.read(SerializerFixtures::Todo)
  strings = types.read([:string])
  not_found = router::Response.new(klass: responses::NotFound)

  json = { 'content-type' => 'application/json' }
  problem_json = { 'content-type' => 'application/problem+json' }

  define_method(:serializer) { |*returns| Skyward::API::Serializer.new(returns, label: 'TodosAPI#show (GET /todos/:id)') }

  define_method(:failure) do |returns, value|
    assert_raises(Skyward::API::ReturnTypeError) { serializer(*returns).call(value) }.message
  end

  it 'is frozen' do
    assert_predicate serializer(todo), :frozen?
  end

  describe '#call' do
    describe 'a Created' do
      let(:created) do
        responses::Created.new(
          value: SerializerFixtures::Todo.new(title: 'Ship it'),
          headers: { 'location' => '/todos/1' }
        )
      end

      it 'answers with a 201, its headers, and its value as its type writes it' do
        expected = [201, { **json, 'location' => '/todos/1' }, ['{"title":"Ship it"}']]

        assert_equal expected, serializer(router::Created.new(type: todo)).call(created)
      end

      it "raises naming where its value doesn't fit" do
        message = failure(
          [router::Created.new(type: todo)],
          responses::Created.new(value: SerializerFixtures::Todo.new(title: nil), headers: {})
        )

        assert_equal "TodosAPI#show (GET /todos/:id) returned nil at value.title, which isn't String, " \
                     'in its return type Skyward::API::Responses::Created[SerializerFixtures::Todo]',
                     message
      end

      it "writes a value with a later Created whose value's type fits it" do
        value = responses::Created.new(value: ['a'], headers: {})
        returns = [router::Created.new(type: types.read([:integer])), router::Created.new(type: strings)]

        assert_equal [201, json, ['["a"]']], serializer(*returns).call(value)
      end
    end

    describe 'an Events' do
      let(:sent) { StringIO.new }
      let(:streaming) { serializer(router::Events.new(type: todo)) }

      def events(headers: {}, &block) = Skyward::API::Responses::Events.new(headers:, block:)

      def stream(value) = streaming.call(value).last.block.call(Skyward::API::ByteStream.new(sent))

      it "raises naming where an event doesn't fit its type" do
        message = 'TodosAPI#show (GET /todos/:id) returned nil at event.title, which isn\'t String, ' \
                  'in its return type Skyward::API::Responses::Events[SerializerFixtures::Todo]'

        assert_raises_with_message(Skyward::API::ReturnTypeError, message) do
          stream(events { |stream| stream.push(SerializerFixtures::Todo.new(title: nil)) })
        end
      end

      it 'answers with a 200 that no cache keeps and no proxy buffers or compresses' do
        status, headers, = streaming.call(events)
        expected = {
          'content-type' => 'text/event-stream',
          'cache-control' => 'no-store, no-transform',
          'x-accel-buffering' => 'no'
        }

        assert_equal [200, expected], [status, headers]
      end

      it 'answers with its headers, over the defaults' do
        value = events(headers: { 'cache-control' => 'no-store', 'x-feed' => 'todos' })
        headers = streaming.call(value).fetch(1)

        assert_equal %w[no-store todos], headers.values_at('cache-control', 'x-feed')
      end

      it 'streams each event as its type writes it' do
        stream(events { |stream| stream.push(SerializerFixtures::Todo.new(title: 'Ship it')) })

        assert_equal %(data: {"title":"Ship it"}\n\n), sent.string
      end
    end

    it 'answers a Bytes with a 200 of its content type that nothing compresses, its headers and its block' do
      block = ->(_stream) {}
      value = responses::Bytes.new(content_type: 'text/csv', headers: { 'x-rows' => '2' }, block:)
      headers = { 'content-type' => 'text/csv', 'cache-control' => 'no-transform', 'x-rows' => '2' }

      assert_equal [200, headers, Skyward::API::Serializer::Producer.new(block:)],
                   serializer(router::Bytes.new).call(value)
    end

    it 'answers a NoContent with a 204, a copy of its headers, and no body' do
      headers = { 'x-done' => 'yes' }.freeze
      no_content = router::Response.new(klass: responses::NoContent)
      status, answered, body = serializer(no_content).call(responses::NoContent.new(headers:))

      assert_equal [204, headers, [], false], [status, answered, body, answered.frozen?]
    end

    describe 'a problem' do
      it 'answers with its status, problem+json and its headers, and a body with its detail' do
        value = responses::NotFound.new(detail: 'Todo 42 does not exist', headers: { 'x-hint' => 'search' })
        body = '{"type":"about:blank","title":"Not Found","status":404,"detail":"Todo 42 does not exist"}'

        assert_equal [404, { **problem_json, 'x-hint' => 'search' }, [body]], serializer(not_found).call(value)
      end

      it "leaves detail out when it isn't given" do
        body = '{"type":"about:blank","title":"Not Found","status":404}'

        assert_equal [body], serializer(not_found).call(responses::NotFound.new(detail: nil, headers: {})).last
      end

      it 'answers each other problem with its own status and title' do
        classes = [responses::BadRequest, responses::Unauthorized, responses::Forbidden,
                   responses::Conflict, responses::Unprocessable]
        answers = classes.map do |klass|
          serializer(router::Response.new(klass:)).call(klass.new(detail: 'Taken', headers: {}))
        end

        assert_equal(
          [[400, 'Bad Request'], [401, 'Unauthorized'], [403, 'Forbidden'], [409, 'Conflict'],
           [422, 'Unprocessable Content']],
          answers.map { |status, _, body| [status, JSON.parse(body.first).fetch('title')] }
        )
      end
    end

    it 'answers a Redirect with its status, a location header and its headers, and no body' do
      value = responses::Redirect.new(to: '/todos/1', status: 307, headers: { 'x-moved' => 'yes' })

      assert_equal [307, { 'location' => '/todos/1', 'x-moved' => 'yes' }, []],
                   serializer(router::Response.new(klass: responses::Redirect)).call(value)
    end

    describe 'a Rack triple' do
      rack = router::Rack.new

      it 'answers it as given, so a streaming body passes through untouched' do
        triple = [200, { 'content-type' => 'text/plain' }, ->(stream) { stream.write('Hello') }]

        assert_same triple, serializer(rack).call(triple)
      end

      it 'raises for anything but an Array of an Integer, a Hash and a body' do
        messages = [{ status: 200 }, [200, {}], [:ok, {}, []], [200, [], []]].map { |value| failure([rack], value) }
        expected = %w[Hash Array Array Array].map do |got|
          "TodosAPI#show (GET /todos/:id) returned #{got}, which isn't Skyward::API::rack"
        end

        assert_equal expected, messages
      end

      it 'answers an Array of three items as JSON when an Array member is first' do
        assert_equal [200, json, ['["a","b","c"]']], serializer(strings, rack).call(%w[a b c])
      end

      it "answers a triple an Array member before it can't write as given" do
        triple = [200, {}, ['Hello']]

        assert_same triple, serializer(strings, rack).call(triple)
      end
    end

    it 'answers a value of a type with a 200 and the value as that type writes it' do
      assert_equal [200, json, ['{"title":"Ship it"}']],
                   serializer(todo).call(SerializerFixtures::Todo.new(title: 'Ship it'))
    end

    it 'answers nil with a 200 and null where the type may be null' do
      assert_equal [200, json, ['null']], serializer(types::Nullable.new(type: todo)).call(nil)
    end

    describe 'untyped' do
      anything = types.read(:untyped)
      triple = [204, {}, []]
      gone = responses::NotFound.new(detail: nil, headers: {})

      it 'answers a declared response by its status, whatever wraps the untyped' do
        wrapped = [anything, types::Nullable.new(type: anything), types::Union.new(types: [anything, strings])]
        statuses = wrapped.map { |type| serializer(type, not_found).call(gone).first }

        assert_equal [404, 404, 404], statuses
      end

      it 'answers a declared Rack triple as given' do
        assert_same triple, serializer(anything, router::Rack.new).call(triple)
      end

      it "raises for a response it doesn't declare" do
        assert_equal "TodosAPI#show (GET /todos/:id) returned Skyward::API::Responses::NotFound, which isn't untyped",
                     failure([anything], gone)
      end
    end

    it 'names nil for a hook that returns something else' do
      assert_equal "TodosAPI#show (GET /todos/:id) returned false, which isn't Skyward::API::Responses::NotFound | nil",
                   failure([not_found, router::Nothing.new], false)
    end

    it 'writes a value with the first member it fits' do
      response = serializer(
        router::Created.new(type: todo),
        not_found,
        todo
      ).call(responses::NotFound.new(detail: nil, headers: {}))

      assert_equal 404, response.first
    end

    it "raises for a value no member fits, naming the endpoint, the return type and the value's class" do
      assert_equal 'TodosAPI#show (GET /todos/:id) returned Skyward::API::Responses::Conflict, ' \
                   "which isn't SerializerFixtures::Todo | Skyward::API::Responses::NotFound",
                   failure([todo, not_found], responses::Conflict.new(detail: 'Taken', headers: {}))
    end

    it "raises for a field that doesn't fit, naming where it is" do
      assert_equal "TodosAPI#show (GET /todos/:id) returned 42 at title, which isn't String, " \
                   'in its return type SerializerFixtures::Todo | Skyward::API::Responses::NotFound',
                   failure([todo, not_found], SerializerFixtures::Todo.new(title: 42))
    end
  end
end
