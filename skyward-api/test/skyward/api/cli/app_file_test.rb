# frozen_string_literal: true

require 'stringio'
require 'test_helper'
require 'tmpdir'

describe Skyward::API::CLI::AppFile do
  let(:signatures) { File.expand_path('../../../fixtures/boot/sig', __dir__) }
  let(:app) { %(App = Skyward.app(signatures: #{signatures.inspect}, logger: nil) { |_app| nil }\n) }
  let(:app_defined_at_each_refresh) { [] }

  after do
    Object.send(:remove_const, :App) if Object.const_defined?(:App)
  end

  def directory(app_rb = app)
    Dir.mktmpdir do |tmp|
      directory = File.realpath(tmp)
      File.write(File.join(directory, 'app.rb'), app_rb) if app_rb
      yield directory
    ensure
      $LOADED_FEATURES.delete(File.join(directory, 'app.rb'))
    end
  end

  def refresh
    lambda do |&load|
      app_defined_at_each_refresh << Object.const_defined?(:App)
      load.call
    end
  end

  describe '.run' do
    let(:kernel) do
      Class.new do
        attr_reader :aborted

        def abort(message) = @aborted = message
      end.new
    end
    let(:out) { StringIO.new }
    let(:boot) { Skyward::Core::CLI::Boot.new }

    def run_in(directory, refresh: self.refresh, &output)
      Skyward::API::CLI::AppFile.run(directory, output: out, kernel:, boot:, refresh:, &output)
    end

    it "fails with what's wrong when app.rb has no App to load" do
      directory(nil) do |path|
        run_in(path) { 'unused' }

        assert_equal [Skyward::API::CLI::AppFile.load(path, refresh:), ''], [kernel.aborted, out.string]
      end
    end

    it "writes what it makes of app.rb's App" do
      directory do |path|
        run_in(path) { |loaded| "#{loaded.equal?(App)} #{loaded.endpoints.size}\n" }

        assert_equal ["true 0\n", nil], [out.string, kernel.aborted]
      end
    end

    it 'loads app.rb without a database' do
      directory do |path|
        database_at_load = nil
        note_database = lambda do |&load|
          database_at_load = boot.database?
          load.call
        end
        run_in(path, refresh: note_database) { '' }

        assert_same false, database_at_load
      end
    end

    it "fails with only the message of an app that doesn't boot" do
      directory(%(App = Skyward.app(logger: nil) { |app| app.mount Object.new }\n)) do |path|
        run_in(path) { 'unused' }

        assert_equal ['mount takes a Skyward::API instance, got #<Object>', ''],
                     [kernel.aborted&.sub(/#<Object:\S+>\z/, '#<Object>'), out.string]
      end
    end

    it 'fails with only the message of a boot error from what it makes of the app' do
      directory do |path|
        run_in(path) { raise Skyward::Core::BootError, 'Two operations share an ID.' }

        assert_equal ['Two operations share an ID.', ''], [kernel.aborted, out.string]
      end
    end
  end

  describe '.load' do
    it 'names the directory and what app.rb must assign when it has no app.rb, refreshing nothing' do
      directory(nil) do |path|
        assert_equal ["skyward: no app.rb in #{path}. Run skyward where your app's app.rb assigns " \
                      'App = Skyward.app { ... }.', []],
                     [Skyward::API::CLI::AppFile.load(path, refresh:), app_defined_at_each_refresh]
      end
    end

    it 'loads app.rb inside refresh, and returns its App' do
      directory do |path|
        loaded = Skyward::API::CLI::AppFile.load(path, refresh:)

        assert_equal [true, [false]], [loaded.equal?(App), app_defined_at_each_refresh]
      end
    end

    it 'names the file and what it must assign when it assigns no App' do
      directory("Todos = 1\n") do |path|
        assert_equal "skyward: #{path}/app.rb doesn't assign a Skyward app to App. Assign App = Skyward.app { ... }.",
                     Skyward::API::CLI::AppFile.load(path, refresh:)
      end
    ensure
      Object.send(:remove_const, :Todos) if Object.const_defined?(:Todos)
    end

    it "names the file and what it must assign when its App isn't a Skyward app" do
      directory("App = ->(_env) { [200, {}, []] }\n") do |path|
        assert_equal "skyward: #{path}/app.rb doesn't assign a Skyward app to App. Assign App = Skyward.app { ... }.",
                     Skyward::API::CLI::AppFile.load(path, refresh:)
      end
    end
  end

  describe '.assigned' do
    it 'is nil without an App' do
      assert_nil Skyward::API::CLI::AppFile.assigned
    end
  end
end
