# frozen_string_literal: true

require 'minitest'

module Minitest::Assertions
  # @rbs klass: Class
  # @rbs message: String | Regexp
  # @rbs &: () -> void
  # @rbs return: void
  def assert_raises_with_message(klass, message, &)
    raised = assert_raises(klass, &).message
    message.is_a?(Regexp) ? assert_match(message, raised) : assert_equal(message, raised)
  end
end
