# frozen_string_literal: true

require 'json'
require 'open3'
require 'test_helper'
require 'tmpdir'

describe 'skyward openapi' do
  def documented_todo(database_url)
    output, = Open3.capture2e(
      { 'DATABASE_URL' => database_url },
      Gem.ruby,
      Gem.bin_path('skyward-core', 'skyward'),
      'openapi',
      chdir: File.expand_path('../fixtures/openapi', __dir__)
    )
    JSON.parse(output).fetch('components').fetch('schemas').fetch('Todo').fetch('properties').keys
  end

  it 'documents a table class without creating its SQLite database' do
    Dir.mktmpdir do |directory|
      documented = documented_todo("sqlite://#{directory}/todos.sqlite3")

      assert_equal [%w[id title], []], [documented, Dir.children(directory)]
    end
  end

  it 'documents a table class with no PostgreSQL to connect to' do
    assert_equal %w[id title], documented_todo('postgres://localhost:1/todos')
  end
end
