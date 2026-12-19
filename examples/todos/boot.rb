# frozen_string_literal: true

# rbs_inline: enabled

require 'skyward/api'
require 'skyward/orm'
require 'zeitwerk'

loader = Zeitwerk::Loader.new
loader.push_dir("#{__dir__}/lib")
loader.push_dir("#{__dir__}/modules")
loader.inflector.inflect('api' => 'API', 'health_api' => 'HealthAPI')
loader.enable_reloading if ENV['RACK_ENV'] == 'development'
loader.setup
loader.eager_load

Skyward.connect(ENV.fetch('DATABASE_URL', "sqlite://#{__dir__}/db/todos.sqlite3"))
