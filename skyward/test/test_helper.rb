# frozen_string_literal: true

require 'minitest/autorun'
require 'skyward'
require_relative '../../tooling/test/support/assert_raises_with_message'
require_relative '../../tooling/test/support/test_order'
require_relative '../../tooling/test/support/test_order_reporter'

module TestDatabase
  extend self

  NO_SIGNATURES = File.join(__dir__, 'no-signatures')

  CLOSE_OTHER_CONNECTIONS = 'SELECT pg_terminate_backend(pid) FROM pg_stat_activity ' \
                            'WHERE datname = current_database() AND pid <> pg_backend_pid()'
  EMPTY_SCHEMA = ['DROP SCHEMA IF EXISTS public CASCADE', 'CREATE SCHEMA public'].freeze

  def url(kind = ENV.fetch('TEST_DATABASE', 'sqlite'))
    case kind
    when 'sqlite' then 'sqlite://:memory:'
    when 'postgresql' then emptied(postgres_url)
    else raise ArgumentError, "TEST_DATABASE is sqlite or postgresql, not #{kind.inspect}"
    end
  end

  private

  def postgres_url
    ENV.fetch('TEST_POSTGRES_URL') do
      raise 'Set TEST_POSTGRES_URL to a PostgreSQL database the tests can empty. CONTRIBUTING.md says how.'
    end
  end

  def emptied(url)
    Skyward.connect(url, signatures: NO_SIGNATURES, check: false)
    [CLOSE_OTHER_CONNECTIONS, *EMPTY_SCHEMA].each { |sql| Skyward.query(sql) }
    url
  end
end

Minitest.register_plugin(TestOrder) if ENV.key?('TEST_ORDER_REPORT')
