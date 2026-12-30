# frozen_string_literal: true

require 'open3'
require 'test_helper'
require 'tmpdir'

describe 'skyward/core/commands.rb' do
  describe 'signatures' do
    it "runs in the directory it's run in" do
      Dir.mktmpdir do |directory|
        output, status = Open3.capture2e(
          Gem.ruby,
          Gem.bin_path('skyward-core', 'skyward'),
          'signatures',
          chdir: directory
        )

        assert_equal [1, true], [status.exitstatus, output.start_with?('skyward: ')], output
      end
    end
  end
end
