# frozen_string_literal: true

require 'json'
require 'stringio'
require 'test_helper'

describe Skyward::API::EventStream do
  let(:sent) { StringIO.new }
  let(:stream) do
    Skyward::API::EventStream.new(Skyward::API::ByteStream.new(sent), encode: ->(data) { JSON.generate(data) })
  end

  it 'is frozen' do
    assert_predicate stream, :frozen?
  end

  describe '#push' do
    { 'line feed' => "\n", 'carriage return' => "\r", 'null' => "\0" }.each do |name, character|
      it "raises for an id with a #{name}, which would smuggle in fields of its own or be ignored" do
        id = "1#{character}data: 2"

        assert_raises_with_message(
          ArgumentError,
          "An event's id: can't contain a line break or a null: #{id.inspect}"
        ) { stream.push({}, id:) }
      end
    end

    it 'raises for an event name with a line break' do
      assert_raises_with_message(
        ArgumentError,
        %(An event's event: can't contain a line break or a null: "a\\nb")
      ) { stream.push({}, event: "a\nb") }
    end

    it 'sends the data encoded, as one event' do
      stream.push({ text: "two\nlines" })

      assert_equal %(data: {"text":"two\\nlines"}\n\n), sent.string
    end

    it 'sends the id and the event name before the data' do
      stream.push(1, event: 'done', id: '42')

      assert_equal "id: 42\nevent: done\ndata: 1\n\n", sent.string
    end
  end

  it '#ping sends a comment, which no client sees as an event' do
    stream.ping

    assert_equal ":\n\n", sent.string
  end
end
