# frozen_string_literal: true

require 'test_helper'
require 'test_selection'
require 'tmpdir'

describe TestSelection do
  gate = "-r#{TestSelection::COVERAGE_GATE}"

  describe '.files' do
    it 'runs the files requested' do
      assert_equal %w[test/a_test.rb test/b_test.rb], TestSelection.files('test/a_test.rb,test/b_test.rb', ['x'])
    end

    it 'runs the whole suite when none are requested' do
      assert_equal %w[test/a_test.rb], TestSelection.files(nil, %w[test/a_test.rb])
    end
  end

  describe '.ruby_options' do
    in_suite = lambda do |&block|
      Dir.mktmpdir do |directory|
        Dir.mkdir(File.join(directory, 'test'))
        %w[a b].each { |name| File.write(File.join(directory, "test/#{name}_test.rb"), '') }
        Dir.chdir(directory) { block.call(Dir['test/*_test.rb']) }
      end
    end

    it "doesn't gate coverage on a run given test options, which may skip tests" do
      in_suite.call { |suite| assert_empty TestSelection.ruby_options(suite, suite, '-n /a/') }
    end

    it "doesn't gate coverage on a run of only some of the tests" do
      in_suite.call { |suite| assert_empty TestSelection.ruby_options(['test/a_test.rb'], suite, nil) }
    end

    it 'gates coverage on a run of the whole suite, however the files were named' do
      in_suite.call { |suite| assert_equal [gate], TestSelection.ruby_options(['./test/*_test.rb'], suite, nil) }
    end
  end
end
