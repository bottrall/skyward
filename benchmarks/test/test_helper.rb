# frozen_string_literal: true

require 'minitest/autorun'
require 'tmpdir'
require_relative '../boot'

Skyward.connect('sqlite://:memory:', check: false)
Bench::Queries.prepare('sqlite')

POSTGRES = ENV['TEST_POSTGRES_URL']&.then { |url| Skyward.connect(url, check: false, default: false) }
Skyward.using(POSTGRES) { Bench::Queries.prepare('postgresql') } if POSTGRES
