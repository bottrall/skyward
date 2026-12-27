# frozen_string_literal: true

require 'stringio'
require 'test_helper'

describe Skyward::API::ByteStream do
  let(:sent) { StringIO.new }
  let(:stream) { Skyward::API::ByteStream.new(sent) }

  it 'is frozen' do
    assert_predicate stream, :frozen?
  end

  describe '#write' do
    it "raises for a chunk that isn't a String, which a server could take as the client leaving" do
      assert_raises_with_message(ArgumentError, 'A stream writes Strings, not nil') { stream.write(nil) }
    end

    it 'raises DisconnectedError, whatever the server raises, once the client has gone' do
      sent.define_singleton_method(:write) { |_chunk| raise 'the connection was reset' }

      assert_raises(Skyward::API::DisconnectedError) { stream.write('a') }
    end

    it 'sends what it was given even if its String is then reused, because Falcon reads it later' do
      queued = []
      sent.define_singleton_method(:write) { |chunk| queued << chunk }
      buffer = +'a'
      stream.write(buffer)
      buffer.replace('b')
      stream.write(buffer)

      assert_equal %w[a b], queued
    end

    it 'sends each chunk straight away' do
      flushed = []
      sent.define_singleton_method(:flush) { flushed << string.dup }
      stream.write('a,')
      stream.write('b')

      assert_equal ['a,', 'a,b'], flushed
    end
  end
end
