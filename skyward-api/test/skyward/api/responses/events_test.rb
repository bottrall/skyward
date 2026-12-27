# frozen_string_literal: true

require 'test_helper'

describe Skyward::API::Responses::Events do
  it 'is frozen' do
    assert_predicate Skyward::API::Responses::Events.new(headers: {}, block: ->(_stream) {}), :frozen?
  end
end
