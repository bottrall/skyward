# frozen_string_literal: true

require 'fileutils'
require 'test_helper'
require 'tmpdir'

describe Skyward::Core::Signatures::Files do
  files = Skyward::Core::Signatures::Files

  let(:directory) { Dir.mktmpdir }

  after { FileUtils.rm_rf(directory) }

  describe '.read' do
    it "reads nothing from a directory that doesn't exist" do
      assert_empty files.read(File.join(directory, 'missing'))
    end

    it 'reads every .rbs file under the directory, however deep, by its path there' do
      files.write(directory, { 'a.rbs' => 'a', 'b/c.rbs' => 'c', 'd.rb' => 'd' })

      assert_equal({ 'a.rbs' => 'a', 'b/c.rbs' => 'c' }, files.read(directory))
    end
  end

  describe '.write' do
    it 'writes only the files whose content changed' do
      files.write(directory, { 'a.rbs' => 'a', 'b.rbs' => 'b' })
      path = File.join(directory, 'a.rbs')
      File.utime(Time.at(0), Time.at(0), path)
      files.write(directory, { 'a.rbs' => 'a', 'b.rbs' => 'new' })

      assert_equal [Time.at(0), 'new'], [File.mtime(path), File.read(File.join(directory, 'b.rbs'))]
    end

    it 'removes every other .rbs file, and the directories that leaves empty' do
      files.write(directory, { 'a.rbs' => 'a', 'gone/deep/gone.rbs' => 'gone' })
      files.write(directory, { 'a.rbs' => 'a' })

      assert_equal %w[a.rbs], Dir.children(directory)
    end
  end
end
