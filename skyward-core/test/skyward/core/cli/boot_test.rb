# frozen_string_literal: true

require 'test_helper'

describe Skyward::Core::CLI::Boot do
  let(:boot) { Skyward::Core::CLI::Boot.new }

  describe '#database?' do
    it 'is on' do
      assert_predicate boot, :database?
    end
  end

  describe '#without_database' do
    it 'turns the database off for the block' do
      refute(boot.without_database { boot.database? })
    end

    it "returns the block's value" do
      assert_equal(:booted, boot.without_database { :booted })
    end

    it 'turns it back on afterwards' do
      boot.without_database { nil }

      assert_predicate boot, :database?
    end

    it 'turns it back on when the block raises' do
      begin
        boot.without_database { raise Skyward::Core::BootError }
      rescue Skyward::Core::BootError
        nil
      end

      assert_predicate boot, :database?
    end
  end
end
