# frozen_string_literal: true

require 'test_helper'

describe Skyward::API::Responses::Created do
  it 'is frozen' do
    assert_predicate Skyward::API::Responses::Created.new(value: 1, headers: {}), :frozen?
  end
end
