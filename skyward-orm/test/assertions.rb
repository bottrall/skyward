# frozen_string_literal: true

module Minitest::Assertions
  def assert_raises_with_violation(violation, &)
    assert_equal violation, assert_raises(Skyward::ORM::ViolationError, &).violation
  end
end
