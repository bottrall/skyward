# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../boot'
require_relative '../../tooling/test/support/assert_raises_with_message'
require_relative '../../tooling/test/support/test_order'
require_relative '../../tooling/test/support/test_order_reporter'

Skyward.connect('sqlite://:memory:', check: false)
Bench::Queries.prepare('sqlite')

POSTGRES = ENV['TEST_POSTGRES_URL']&.then { |url| Skyward.connect(url, check: false, default: false) }
Skyward.using(POSTGRES) { Bench::Queries.prepare('postgresql') } if POSTGRES

Minitest.register_plugin(TestOrder) if ENV.key?('TEST_ORDER_REPORT')
