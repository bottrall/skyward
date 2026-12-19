# frozen_string_literal: true

require 'minitest/autorun'
require 'skyward/core'
require_relative '../../tooling/lib/assert_raises_with_message'
require_relative '../../tooling/lib/test_order'
require_relative '../../tooling/lib/test_order/reporter'

Minitest.register_plugin(TestOrder) if ENV.key?('TEST_ORDER_REPORT')
