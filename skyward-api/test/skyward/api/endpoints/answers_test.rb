# frozen_string_literal: true

require 'test_helper'

describe Skyward::API::Endpoints::Answers do
  router = Skyward::API::Routing::Router
  text = Skyward::Core::Types.read(:string)

  define_method(:read) { |returns, others = nil| Skyward::API::Endpoints::Answers.read(returns, others) }

  def response(klass) = Skyward::API::Routing::Router::Response.new(klass:)

  describe '.response?' do
    it 'is true for a value a response helper makes' do
      assert Skyward::API::Endpoints::Answers.response?(Skyward.forbidden('Admins only'))
    end

    it 'is false for any other value' do
      refute Skyward::API::Endpoints::Answers.response?('Ada')
    end
  end

  describe '.read' do
    it "refuses a returns: that's neither a type nor a response" do
      assert_raises_with_message(ArgumentError, /\A:not_fond isn't a type/) { read(:not_fond) }
    end

    it "refuses an or: that's a type, suggesting nothing close to none" do
      assert_raises_with_message(
        ArgumentError,
        'or: takes responses, such as :not_found or created(Todo), not [:string].'
      ) { read(:string, [[:string]]) }
    end

    it 'suggests the closest response for a misspelt or:' do
      assert_raises_with_message(ArgumentError, /not :not_fond\. Did you mean :not_found\?\z/) do
        read(:string, :not_fond)
      end
    end

    it 'reads a type' do
      assert_equal [text], read(:string)
    end

    it 'reads :rack and :stream_bytes' do
      assert_equal [router::Rack.new, router::Bytes.new], read(:rack, :stream_bytes)
    end

    it 'keeps what created and stream_events make' do
      made = [router::Created.new(type: text), router::Events.new(type: text)]

      assert_equal made, read(*made)
    end

    it 'reads one response or several, each once' do
      not_found = response(Skyward::API::Responses::NotFound)
      conflict = response(Skyward::API::Responses::Conflict)

      assert_equal [[text, not_found], [text, not_found, conflict]],
                   [read(:string, :not_found), read(:string, %i[not_found conflict not_found])]
    end
  end
end
