# frozen_string_literal: true

require 'test_helper'

describe Skyward::API::Middleware::ErrorReporter do
  let(:trail) { [] }
  let(:logger) do
    Class.new do
      def initialize(trail)
        @trail = trail
      end

      def info(message) = @trail << [:log, JSON.parse(message, symbolize_names: true)]
    end.new(trail)
  end
  let(:on_error) { ->(exception, env) { trail << [:report, exception, env] } }
  let(:error_message) { 'todo 42 is secret' }
  let(:error) { RuntimeError.new(error_message).tap { |raised| raised.set_backtrace(['todos.rb:7']) } }
  let(:logged) do
    {
      level: 'error',
      request_id: 'abc-123',
      class: 'RuntimeError',
      message: error_message,
      backtrace: ['todos.rb:7']
    }
  end
  let(:env) { { 'skyward.request_id' => 'abc-123' } }
  let(:reporter) { Skyward::API::Middleware::ErrorReporter.new(logger:, on_error:) }

  it 'is frozen' do
    assert_predicate reporter, :frozen?
  end

  describe '#call' do
    describe 'with no logger' do
      let(:logger) { nil }

      it 'still reports the exception' do
        reporter.call(error, env)

        assert_equal [[:report, error, env]], trail
      end
    end

    describe 'with no hook' do
      let(:on_error) { nil }

      it 'still logs the exception' do
        reporter.call(error, env)

        assert_equal [[:log, logged]], trail
      end
    end

    describe 'with a hook that raises' do
      let(:hook_error) { IOError.new('reporter is down').tap { |raised| raised.set_backtrace(['reporter.rb:3']) } }
      let(:on_error) { ->(_exception, _env) { raise hook_error } }

      it "logs the hook's exception too" do
        reporter.call(error, env)
        hook_logged = { **logged, class: 'IOError', message: 'reporter is down', backtrace: ['reporter.rb:3'] }

        assert_equal [[:log, logged], [:log, hook_logged]], trail
      end
    end

    describe "with a message that isn't valid UTF-8" do
      let(:error_message) { "no todo \xFF" }

      it 'logs it scrubbed, as JSON.generate raises on invalid UTF-8, and reports it' do
        reporter.call(error, env)

        assert_equal [[:log, { **logged, message: 'no todo �' }], [:report, error, env]], trail
      end
    end

    it 'logs the exception as a JSON line, then reports it with the env' do
      reporter.call(error, env)

      assert_equal [[:log, logged], [:report, error, env]], trail
    end
  end
end
