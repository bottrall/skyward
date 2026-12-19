# frozen_string_literal: true

require 'minitest/autorun'
require 'skyward/api'

module Minitest::Assertions
  def assert_raises_with_message(klass, message_or_pattern, &)
    message = assert_raises(klass, &).message
    return assert_match(message_or_pattern, message) if message_or_pattern.is_a?(Regexp)

    assert_equal(message_or_pattern, message)
  end
end
