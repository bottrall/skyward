# frozen_string_literal: true

require 'minitest/autorun'
require 'assert_raises_with_message'
require 'test_order'
require 'test_order/reporter'

Minitest.register_plugin(TestOrder) if ENV.key?('TEST_ORDER_REPORT')
