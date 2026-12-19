# frozen_string_literal: true

require 'minitest/autorun'
require 'skyward/core'
require_relative '../../tooling/test/support/assert_raises_with_message'
require_relative '../../tooling/test/support/test_order'
require_relative '../../tooling/test/support/test_order_reporter'

Minitest.register_plugin(TestOrder) if ENV.key?('TEST_ORDER_REPORT')
