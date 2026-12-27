# frozen_string_literal: true

require 'test_helper'

describe Skyward::API::Middleware::Utf8 do
  it '.scrub reads bytes as UTF-8, replacing those that are not' do
    assert_equal 'Café �', Skyward::API::Middleware::Utf8.scrub("Café \xFF".b)
  end
end
