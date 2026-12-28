# frozen_string_literal: true

require 'fileutils'
require 'test_helper'
require 'tmpdir'

describe Skyward::Core::Signatures do
  signatures = Skyward::Core::Signatures

  let(:directory) { File.realpath(Dir.mktmpdir) }
  let(:generated) { File.join(directory, 'sig/generated') }

  after do
    FileUtils.rm_rf(directory)
    Object.send(:remove_const, :SignaturesTodo) if Object.const_defined?(:SignaturesTodo)
  end

  def files = Skyward::Core::Signatures::Files.read(generated)

  def capture(files)
    lambda do |_env, command, _chdir|
      output = command.find { |arg| arg.start_with?('--output=') }.delete_prefix('--output=')
      Skyward::Core::Signatures::Files.write(output, files)
      ['', true]
    end
  end

  def define_todo(type = ':integer')
    path = File.join(directory, 'todo.rb')
    File.write(path, "SignaturesTodo = Skyward.data { field :id, #{type}, description: 'The ID.' }\n")
    load path
  end

  describe '.refresh' do
    it 'only loads the app without rbs-inline' do
      loaded = signatures.refresh(directory, rbs_inline: nil, capture: ->(*) { raise 'ran' }) { :app }

      assert_equal [:app, {}], [loaded, files]
    end

    it "writes what the app's comments declare before it loads, and what its classes declare after" do
      before = nil
      loaded = signatures.refresh(
        directory,
        rbs_inline: '/gems/rbs-inline',
        capture: capture({ 'app.rbs' => "App: untyped\n" })
      ) do
        before = files
        define_todo
        :app
      end

      assert_equal [:app, { 'app.rbs' => "App: untyped\n" }, %w[app.rbs skyward.rbs], true],
                   [loaded, before, files.keys.sort,
                    files.fetch('skyward.rbs').include?('class SignaturesTodo < ::Data')]
    end

    it "keeps the classes' last signatures while the app loads, without declaring anything twice" do
      Skyward::Core::Signatures::Files.write(generated, { 'skyward.rbs' => "class SignaturesTodo < ::Data\nend\n" })
      before = nil
      signatures.refresh(
        directory,
        rbs_inline: '/gems/rbs-inline',
        capture: capture({ 'app.rbs' => "SignaturesTodo: untyped\nApp: untyped\n" })
      ) { before = files }

      assert_equal({ 'app.rbs' => "App: untyped\n", 'skyward.rbs' => "class SignaturesTodo < ::Data\nend\n" }, before)
    end

    it "declares a new class that's reopened once while the app loads, wherever its methods are typed" do
      FileUtils.mkdir_p(File.join(directory, 'sig'))
      File.write(File.join(directory, 'sig/todo.rbs'), "class SignaturesTodo\nend\n")
      before = nil
      signatures.refresh(
        directory,
        rbs_inline: '/gems/rbs-inline',
        capture: capture({ 'app.rbs' => "SignaturesTodo: untyped\nReopened: untyped\nclass Reopened\nend\n" })
      ) { before = files }

      assert_equal({ 'app.rbs' => "class Reopened\nend\n" }, before)
    end

    it "replaces the classes' last signatures when they don't parse, such as after a merge conflict" do
      Skyward::Core::Signatures::Files.write(generated, { 'skyward.rbs' => "<<<<<<< HEAD\nclass SignaturesTodo\n" })
      signatures.refresh(directory, rbs_inline: '/gems/rbs-inline', capture: capture({})) { define_todo }

      assert_match(/\Aclass SignaturesTodo < ::Data$/, files.fetch('skyward.rbs'))
    end

    it 'changes nothing the second time' do
      define_todo
      capture = capture({ 'todo.rbs' => "SignaturesTodo: untyped\nLIMIT: 1\n" })
      first, second = Array.new(2) do
        signatures.refresh(directory, rbs_inline: '/gems/rbs-inline', capture:) { :app }
        Dir[File.join(generated, '*')].to_h { |path| [path, [File.read(path), File.mtime(path)]] }
      end

      assert_equal first, second
    end
  end

  describe '.complete' do
    it "is the comments' signatures without what the classes declare, and the classes'" do
      define_todo
      complete = signatures.complete(directory, { 'todo.rbs' => "SignaturesTodo: untyped\nLIMIT: 1\n" })

      assert_equal ["LIMIT: 1\n", %w[todo.rbs skyward.rbs]], [complete.fetch('todo.rbs'), complete.keys]
    end

    it "keeps a type the app names itself, and not the classes' own, past a signature that doesn't parse" do
      define_todo('enum(:low, :high)')
      FileUtils.mkdir_p(File.join(directory, 'sig'))
      File.write(File.join(directory, 'sig/broken.rbs'), 'class')
      own = "class SignaturesTodo\n  type id = :low\nend\n"
      complete = signatures.complete(directory, { 'todo.rbs' => own })

      assert_equal [own, false], [complete.fetch('todo.rbs'), complete.fetch('skyward.rbs').include?('type id')]
    end
  end
end
