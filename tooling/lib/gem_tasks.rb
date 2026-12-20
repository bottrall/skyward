# frozen_string_literal: true

require 'rake/testtask'
require_relative 'test_selection'

suite = FileList['test/**/*_test.rb']
test_files = TestSelection.files(ENV.delete('TEST'), suite)

Rake::TestTask.new do |t|
  t.libs = %w[lib test]
  t.test_files = test_files
  t.warning = false
  t.ruby_opts.concat(TestSelection.ruby_options(test_files, suite, ENV.fetch('TESTOPTS', nil)))
end
