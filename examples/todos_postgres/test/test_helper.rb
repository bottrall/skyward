# frozen_string_literal: true

require 'minitest/autorun'
require 'skyward/orm'
require 'stringio'
require_relative '../../../tooling/test/support/assert_raises_with_message'
require_relative '../../../tooling/test/support/test_order'
require_relative '../../../tooling/test/support/test_order_reporter'

ENV['DATABASE_URL'] = ENV.fetch('TEST_DATABASE_URL', 'postgres://localhost/todos_test')

test_report = $stdout
$stdout = StringIO.new
Skyward::ORM::Connection::SESSION.without_check { require_relative '../app' }
$stdout = test_report
Skyward.migrate(File.expand_path('../db/migrate', __dir__))

Minitest::Test.include(Skyward::ORM::Transactional)

Minitest.register_plugin(TestOrder) if ENV.key?('TEST_ORDER_REPORT')
