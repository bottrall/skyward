# frozen_string_literal: true

require 'test_helper'

describe Skyward::API::Middleware::Rescue do
  let(:reported) { [] }
  let(:report) { ->(exception, env) { reported << [exception, env] } }
  let(:development) { false }
  let(:error_message) { 'todo 42 is secret' }
  let(:error) { RuntimeError.new(error_message).tap { |raised| raised.set_backtrace(['todos.rb:7']) } }
  let(:failing) { ->(_env) { raise error } }
  let(:problem) { { type: 'about:blank', title: 'Internal Server Error', status: 500, request_id: 'abc-123' } }
  let(:env) { { 'REQUEST_METHOD' => 'GET', 'PATH_INFO' => '/todos/42', 'skyward.request_id' => 'abc-123' } }

  def rescued(app) = Skyward::API::Middleware::Rescue.new(app, report:, development:)

  def body(response) = JSON.parse(response.last.join, symbolize_names: true)

  it 'is frozen' do
    assert_predicate rescued(failing), :frozen?
  end

  describe '#call' do
    it "returns the app's response, even an error it returns, without reporting it" do
      response = [404, { 'content-type' => 'application/problem+json' }, ['{}']]

      assert_equal [response, []], [rescued(->(_env) { response }).call(env), reported]
    end

    it "leaves an exception that isn't a StandardError alone" do
      assert_raises(Interrupt) { rescued(->(_env) { raise Interrupt }).call(env) }
    end

    it 'answers an exception with a 500 problem with the request ID, but not the message, which can carry data' do
      status, headers, = response = rescued(failing).call(env)

      assert_equal [500, { 'content-type' => 'application/problem+json' }, problem], [status, headers, body(response)]
    end

    it 'reports the exception with the env' do
      rescued(failing).call(env)

      assert_equal [[error, env]], reported
    end

    it 'answers HEAD with an empty body, even if the app rewrites the method' do
      rewrite = lambda do |request|
        request['REQUEST_METHOD'] = 'GET'
        raise error
      end

      assert_equal [500, { 'content-type' => 'application/problem+json' }, []],
                   rescued(rewrite).call(env.merge('REQUEST_METHOD' => 'HEAD'))
    end

    describe 'in development' do
      let(:development) { true }

      it "adds the exception's class, message and backtrace to the 500" do
        expected = { detail: 'RuntimeError: todo 42 is secret', backtrace: ['todos.rb:7'] }

        assert_equal expected, body(rescued(failing).call(env)).slice(:detail, :backtrace)
      end

      describe "with a message that isn't valid UTF-8" do
        let(:error_message) { "no todo \xFF" }

        it 'scrubs it from the detail' do
          assert_equal 'RuntimeError: no todo �', body(rescued(failing).call(env))[:detail]
        end
      end
    end

    describe 'with development: left to the environment' do
      def backtrace(rack_env, app_env = nil)
        saved = ENV.slice('RACK_ENV', 'APP_ENV')
        ENV.update('RACK_ENV' => rack_env, 'APP_ENV' => app_env)
        body(Skyward::API::Middleware::Rescue.new(failing, report:).call(env))[:backtrace]
      ensure
        ENV.update('RACK_ENV' => saved['RACK_ENV'], 'APP_ENV' => saved['APP_ENV'])
      end

      it 'adds the backtrace when RACK_ENV is development' do
        assert_equal ['todos.rb:7'], backtrace('development')
      end

      it "adds the backtrace when APP_ENV is development and RACK_ENV isn't set" do
        assert_equal ['todos.rb:7'], backtrace(nil, 'development')
      end

      it 'leaves out the backtrace when RACK_ENV is anything else, whatever APP_ENV says' do
        assert_nil backtrace('production', 'development')
      end
    end
  end
end
