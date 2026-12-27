# frozen_string_literal: true

require 'delegate'
require 'stringio'
require 'test_helper'

describe Skyward::API::Assembly::Dispatcher::StreamBody do
  let(:reported) { [] }
  let(:closable_with_an_error) do
    Class.new do
      attr_reader :closed_with

      def write(_chunk) = raise('the connection was reset')

      def close(error = nil)
        @closed_with = [error]
      end
    end.new
  end

  def body(&block) = Skyward::API::Assembly::Dispatcher::StreamBody.new(block, report: ->(error) { reported << error })

  it 'is frozen' do
    assert_predicate body(&:write), :frozen?
  end

  describe '#call' do
    describe 'when the client leaves' do
      it 'runs what the block ensures, closes the stream with no error and reports nothing' do
        ensured = []
        body do |stream|
          stream.write('a')
        ensure
          ensured << :unsubscribed
        end.call(closable_with_an_error)

        assert_equal [[:unsubscribed], [nil], []], [ensured, closable_with_an_error.closed_with, reported]
      end
    end

    describe 'when the block raises' do
      let(:error) { RuntimeError.new('boom') }
      let(:failing) { body { raise error } }

      it "reports it, and closes the stream with it, so the client can't take the response as complete" do
        failing.call(closable_with_an_error)

        assert_equal [[error], [error]], [reported, closable_with_an_error.closed_with]
      end

      it 'reports it, and closes a stream whose close takes no error, even behind a wrapper that hides that' do
        streams = [StringIO.new, SimpleDelegator.new(StringIO.new)]
        streams.each { |stream| failing.call(stream) }

        assert_equal [[error, error], [true, true]], [reported, streams.map(&:closed?)]
      end
    end

    it 'streams what the block writes, then closes the stream' do
      stream = StringIO.new
      body { |bytes| bytes.write('a,b') }.call(stream)

      assert_equal ['a,b', true, []], [stream.string, stream.closed?, reported]
    end
  end
end
