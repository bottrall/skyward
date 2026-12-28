# frozen_string_literal: true

require 'test_helper'
require 'fileutils'
require 'stringio'
require 'tmpdir'

describe Skyward::API::CLI::Check do
  let(:calls) { [] }
  let(:boot) { Skyward::Core::CLI::Boot.new }
  let(:app_rb) { "App = Skyward.app(logger: nil) { |_app| nil }\n" }

  after do
    Object.send(:remove_const, :App) if Object.const_defined?(:App)
  end

  def outcome(passed, detail = '') = Skyward::API::CLI::Check::Outcome.new(passed:, detail:)

  def write(directory, file, source)
    path = File.join(directory, file)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, source)
  end

  def app(files = {})
    Dir.mktmpdir do |tmp|
      directory = File.realpath(tmp)
      files.each { |file, source| write(directory, file, source) }
      yield directory
    ensure
      $LOADED_FEATURES.delete(File.join(directory, 'app.rb'))
    end
  end

  def capture(answers = {}, generates: {})
    lambda do |env, command, chdir|
      calls << [env, command, chdir]
      output = command.find { |arg| arg.start_with?('--output=') }&.delete_prefix('--output=')
      generates.each { |file, source| write(output, file, source) }
      answers.fetch(command[1], ['', true])
    end
  end

  describe '.run' do
    let(:out) { StringIO.new }

    def run_check(directory, rbs_inline: '/gems/rbs-inline', steep: '/gems/steep', answers: {})
      Skyward::API::CLI::Check.run(directory, output: out, capture: capture(answers), boot:, rbs_inline:, steep:)
    end

    it 'reports each check in turn, and returns 0 when every one passes' do
      app('app.rb' => app_rb, 'sig/generated/skyward.rbs' => '', 'Steepfile' => '') do |directory|
        status = run_check(directory, answers: { '/gems/steep' => ["No type error detected.\n", true] })

        assert_equal [0, "Signatures: passed\nSteep: passed\nNo type error detected.\n"],
                     [status, out.string]
      end
    end

    it 'runs every check after one fails, and returns 1' do
      app('app.rb' => '', 'Steepfile' => '') do |directory|
        status = run_check(directory, rbs_inline: nil)
        expected = "Signatures: failed\n#{Skyward::Core::CLI::Sign::INSTALL}Steep: passed\n"

        assert_equal [1, expected], [status, out.string]
      end
    end
  end

  describe '.signatures' do
    def signatures(directory, rbs_inline: '/gems/rbs-inline', answers: {}, generates: {})
      Skyward::API::CLI::Check.signatures(directory, capture: capture(answers, generates:), boot:, rbs_inline:)
    end

    it "fails saying how to install rbs-inline when the bundle doesn't have it" do
      app do |directory|
        assert_equal outcome(false, Skyward::Core::CLI::Sign::INSTALL), signatures(directory, rbs_inline: nil)
      end
    end

    it "fails saying what's wrong when app.rb has no App" do
      app do |directory|
        assert_equal outcome(false, "#{Skyward::API::CLI::AppFile.load(directory)}\n"), signatures(directory)
      end
    end

    it 'boots app.rb without a database' do
      source = "CHECK_BOOT.call\n#{app_rb}"
      database_at_load = nil
      Object.const_set(:CHECK_BOOT, -> { database_at_load = boot.database? })
      app('app.rb' => source) { |directory| signatures(directory) }

      assert_same false, database_at_load
    ensure
      Object.send(:remove_const, :CHECK_BOOT)
    end

    it "fails listing each file that's missing, out of date or no longer generated, and how to regenerate them" do
      app('app.rb' => app_rb, 'sig/generated/a.rbs' => 'old', 'sig/generated/c.rbs' => '') do |directory|
        detail = <<~TEXT
          sig/generated doesn't match the app's Ruby:
            sig/generated/a.rbs is out of date
            sig/generated/c.rbs is no longer generated
            sig/generated/skyward.rbs is missing
          Run `bundle exec skyward signatures` and commit the result.
        TEXT

        assert_equal outcome(false, detail), signatures(directory, generates: { 'a.rbs' => '' })
      end
    end

    it 'says nothing of a provider whose type is unknown until sig/generated is current' do
      source = <<~RUBY
        App = Skyward.app(logger: nil, signatures: "\#{__dir__}/sig") do |app|
          app.provide :user, ->(_request) { 'Ada' }
        end
      RUBY
      app('app.rb' => source) do |directory|
        detail = <<~TEXT
          sig/generated doesn't match the app's Ruby:
            sig/generated/skyward.rbs is missing
          Run `bundle exec skyward signatures` and commit the result.
        TEXT

        assert_equal outcome(false, detail), signatures(directory)
      end
    end

    it 'fails for each provider whose type is unknown' do
      source = <<~RUBY
        CheckLocale = Class.new { def call = 'en' }
        App = Skyward.app(logger: nil, signatures: "\#{__dir__}/sig") do |app|
          app.provide :user, ->(_request) { 'Ada' }
          app.provide :locale, CheckLocale.new
        end
      RUBY
      locale = "class CheckLocale\n  def call: () -> String\nend\n"
      app('app.rb' => source, 'sig/locale.rbs' => locale, 'sig/generated/skyward.rbs' => '') do |directory|
        detail = "The :user provider's `call` has no return type, so `user:` is untyped. " \
                 "Annotate it with `# @rbs return:`, in a class if it's a lambda.\n"

        assert_equal outcome(false, detail), signatures(directory)
      end
    ensure
      Object.send(:remove_const, :CheckLocale)
    end

    it "passes when sig/generated is what the app's Ruby generates" do
      current = { 'app.rbs' => "class Hello\nend\n", 'models/todo.rbs' => "class Todo\nend\n" }
      files = { **current, 'skyward.rbs' => '' }.transform_keys { |file| "sig/generated/#{file}" }

      app({ 'app.rb' => app_rb, **files }) do |directory|
        assert_equal outcome(true), signatures(directory, generates: current)
      end
    end

    it "fails with rbs-inline's output when it fails" do
      app('app.rb' => app_rb) do |directory|
        failure = signatures(directory, answers: { '/gems/rbs-inline' => ["app.rb: syntax error\n", false] })

        assert_equal outcome(false, "rbs-inline couldn't regenerate sig/generated:\napp.rb: syntax error\n\n"), failure
      end
    end

    it "fails with only the message of an app that doesn't boot" do
      app('app.rb' => "App = Skyward.app(logger: nil) { |app| app.provide :body, nil }\n") do |directory|
        assert_match(/\Aprovide :body: Skyward API fills `body:` itself/, signatures(directory).detail)
      end
    end
  end

  describe '.type_check' do
    def type_check(directory, steep: '/gems/steep', answer: ['', true])
      Skyward::API::CLI::Check.type_check(directory, capture: capture({ '/gems/steep' => answer }), steep:)
    end

    it "fails saying how to install Steep when the bundle doesn't have it" do
      app('Steepfile' => '') do |directory|
        assert_equal outcome(false, Skyward::API::CLI::Check::INSTALL_STEEP), type_check(directory, steep: nil)
      end
    end

    it 'fails without a Steepfile, saying what to add' do
      app do |directory|
        detail = "There's no Steepfile in #{directory}. Add one that checks the app's Ruby: " \
                 "`bundle exec steep init` writes one to start from.\n"

        assert_equal outcome(false, detail), type_check(directory)
      end
    end

    it 'runs steep check in the directory, without a daemon' do
      app('Steepfile' => '') do |directory|
        type_check(directory)

        assert_equal [[{}, [Gem.ruby, '/gems/steep', 'check', '--no-daemon'], directory]], calls
      end
    end

    it 'passes or fails as Steep does, with its output' do
      app('Steepfile' => '') do |directory|
        checked = [["No type error detected.\n", true], ["Detected 1 problem\n", false]].map do |answer|
          type_check(directory, answer:)
        end

        assert_equal [outcome(true, "No type error detected.\n"), outcome(false, "Detected 1 problem\n")], checked
      end
    end
  end
end
