# frozen_string_literal: true

require 'rake/testtask'

requested = ENV.delete('TEST')&.split(',')

Rake::TestTask.new do |t|
  t.libs = %w[lib test]
  t.test_files = requested || FileList['test/**/*_test.rb']
  t.warning = false
end
