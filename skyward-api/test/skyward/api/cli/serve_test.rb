# frozen_string_literal: true

require 'test_helper'
require 'fileutils'
require 'tmpdir'

describe Skyward::API::CLI::Serve do
  describe '.run' do
    let(:kernel) do
      Class.new do
        attr_reader :calls

        def initialize
          @calls = []
        end

        def abort(message) = @calls << [:abort, message]

        def exec(*args, **options) = @calls << [:exec, *args, options]
      end.new
    end

    def serve(config_ru: true, env: {}, falcon: '/gems/falcon/bin/falcon')
      Dir.mktmpdir do |directory|
        File.write(File.join(directory, 'config.ru'), "run ->(_env) { [200, {}, []] }\n") if config_ru
        Skyward::API::CLI::Serve.run(directory, env:, falcon:, kernel:)
        yield directory
      end
    end

    it 'fails naming the directory when it has no config.ru' do
      serve(config_ru: false) do |directory|
        message = "skyward: no config.ru in #{directory}. Run skyward serve where your app's config.ru is."

        assert_equal [[:abort, message]], kernel.calls
      end
    end

    it "fails saying how to install Falcon when it can't be loaded" do
      message = "skyward: Falcon isn't installed. Add `gem \"falcon\"` to the Gemfile and run `bundle install`, " \
                'or run config.ru under any Rack server, such as Puma.'

      serve(falcon: nil) { assert_equal [[:abort, message]], kernel.calls }
    end

    it 'runs one Falcon process, from the directory, on localhost and PORT, in development' do
      serve(env: { 'PORT' => '4567' }) do |directory|
        command = [
          :exec,
          { 'RACK_ENV' => 'development' },
          Gem.ruby,
          '/gems/falcon/bin/falcon',
          'serve',
          '--bind',
          'http://localhost:4567',
          '--count',
          '1',
          '--config',
          Skyward::API::CLI::Serve::RACKUP,
          { chdir: directory }
        ]

        assert_equal [command], kernel.calls
      end
    end

    it "keeps a RACK_ENV that's already set" do
      serve(env: { 'RACK_ENV' => 'production' }) do
        assert_includes kernel.calls.first, { 'RACK_ENV' => 'production' }
      end
    end

    it "binds port 9292 when PORT isn't set" do
      serve { assert_includes kernel.calls.first, 'http://localhost:9292' }
    end
  end

  describe '.reloader' do
    let(:build) do
      rack_builder_stand_in = Class.new do
        attr_reader :app

        def run(app)
          @app = app
        end
      end
      ->(config) { rack_builder_stand_in.new.tap { |builder| builder.instance_eval(File.read(config), config, 1) }.app }
    end

    after do
      registered_loaders.select { |loader| loader.dirs.any? { |dir| dir.start_with?(@directory) } }.each(&:unregister)
      $LOADED_FEATURES.reject! { |feature| feature.start_with?(@directory) }
      %i[ServeReloadHello ServeReloadAdmin ServeReloadStaff].each do |name|
        Object.send(:remove_const, name) if Object.const_defined?(name)
      end
    end

    def registered_loaders = Zeitwerk::Registry.loaders.enum_for(:each).to_a

    def hello(path, name = 'ServeReloadHello') = <<~RUBY
      class #{name} < Skyward::API
        description "Says hello."

        get #{path.inspect}, returns: :string
        def greet = "Hello"
      end
    RUBY

    def unlogged_skyward_app(mount)
      %(Skyward.app(logger: nil) { |app| app.mount #{mount} })
    end

    def config(at)
      %(require_relative "hello"\nrun #{unlogged_skyward_app("ServeReloadHello.new, at: #{at.inspect}")}\n)
    end

    def zeitwerk_config(api = 'ServeReloadHello') = <<~RUBY
      require "zeitwerk"

      loader = Zeitwerk::Loader.new
      loader.push_dir("\#{__dir__}/lib")
      loader.enable_reloading
      loader.setup

      run #{unlogged_skyward_app("#{api}.new")}
    RUBY

    let(:refreshes) { [] }

    def refresh
      refreshes << :refreshed
      yield
    end

    let(:scheduled_ticks) { [] }

    def every(interval, &tick) = scheduled_ticks << [interval, tick]

    def app(files = { 'hello.rb' => hello('/hello'), 'config.ru' => config('/') })
      Dir.mktmpdir do |tmp|
        @directory = File.realpath(tmp)
        files.each { |file, source| write(file, source) }
        @now = 0.0
        yield Skyward::API::CLI::Serve.reloader(
          @directory,
          build:,
          clock: -> { @now },
          classes: -> { ObjectSpace.each_object(Class).to_a },
          drop_features: ->(&loaded) { $LOADED_FEATURES.reject!(&loaded) },
          loaders: -> { registered_loaders },
          refresh: method(:refresh),
          every: method(:every)
        )
      end
    end

    def write(file, source)
      path = File.join(@directory, file)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, source)
    end

    def edit(file, source)
      write(file, source)
      @now += 1
      File.utime(Time.at(@now), Time.at(@now), File.join(@directory, file))
    end

    def remove(file)
      File.delete(File.join(@directory, file))
      @now += 1
    end

    def status(app, path) = app.call({ 'REQUEST_METHOD' => 'GET', 'PATH_INFO' => path }).first

    it 'serves the app config.ru builds' do
      app { |served| assert_equal 200, status(served, '/hello') }
    end

    it 'answers a changed route after a reload' do
      app do |served|
        edit('hello.rb', hello('/hi'))

        assert_equal 200, status(served, '/hi')
      end
    end

    it 'no longer answers a removed route after a reload' do
      app do |served|
        edit('hello.rb', hello('/hi'))

        assert_equal 404, status(served, '/hello')
      end
    end

    it 'builds a new app from a changed config.ru' do
      app do |served|
        edit('config.ru', config('/v2'))

        assert_equal 200, status(served, '/v2/hello')
      end
    end

    it 'loads the app inside refresh each time, and in the background every half second without a request' do
      app do
        edit('hello.rb', hello('/hi'))
        interval, tick = scheduled_ticks.first
        tick.call

        assert_equal [0.5, %i[refreshed refreshed]], [interval, refreshes]
      end
    end

    describe 'an app that sets up its own Zeitwerk loader' do
      let(:files) { { 'config.ru' => zeitwerk_config, 'lib/serve_reload_hello.rb' => hello('/hello') } }

      it 'reloads it change after change' do
        app(files) do |served|
          edit('lib/serve_reload_hello.rb', hello('/hi'))
          hi = status(served, '/hi')
          edit('lib/serve_reload_hello.rb', hello('/hey'))

          assert_equal [200, 200, 404], [hi, status(served, '/hey'), status(served, '/hi')]
        end
      end

      it 'recovers once a class that failed to load is fixed' do
        app(files) do |served|
          edit('lib/serve_reload_hello.rb', "class ServeReloadHello < Skyward::API\n")
          broken = status(served, '/hello')
          edit('lib/serve_reload_hello.rb', hello('/hello'))

          assert_equal [500, 200], [broken, status(served, '/hello')]
        end
      end

      it 'recovers once an error below a data class in a class body is fixed' do
        source = <<~RUBY
          class ServeReloadHello < Skyward::API
            description "Says hello."

            Hello = Skyward.data { field :name, :string, description: "Who to greet." }

            get "/hello", returns: %s
            def greet = Hello.new(name: "Ada")
          end
        RUBY
        app({ **files, 'lib/serve_reload_hello.rb' => format(source, 'Hello') }) do |served|
          edit('lib/serve_reload_hello.rb', format(source, 'Helo'))
          broken = status(served, '/hello')
          edit('lib/serve_reload_hello.rb', format(source, 'Hello'))

          assert_equal [500, 200], [broken, status(served, '/hello')]
        end
      end

      it "recovers once a file that failed the loader's setup is fixed" do
        app(files) do |served|
          edit('lib/my-thing.rb', '')
          broken = status(served, '/hello')
          remove('lib/my-thing.rb')
          fixed = status(served, '/hello')
          edit('lib/serve_reload_hello.rb', hello('/hi'))

          assert_equal [500, 200, 200], [broken, fixed, status(served, '/hi')]
        end
      end

      it 'keeps reloading after a namespace is renamed' do
        admin = {
          'config.ru' => zeitwerk_config('ServeReloadAdmin::Users'),
          'lib/serve_reload_admin/users.rb' => hello('/hello', 'ServeReloadAdmin::Users')
        }
        app(admin) do |served|
          File.rename(File.join(@directory, 'lib/serve_reload_admin'), File.join(@directory, 'lib/serve_reload_staff'))
          edit('lib/serve_reload_staff/users.rb', hello('/hello', 'ServeReloadStaff::Users'))
          edit('config.ru', zeitwerk_config('ServeReloadStaff::Users'))
          renamed = status(served, '/hello')
          edit('lib/serve_reload_staff/users.rb', hello('/hi', 'ServeReloadStaff::Users'))

          assert_equal [200, 200], [renamed, status(served, '/hi')]
        end
      end
    end
  end

  describe '.watch' do
    def watch(*files)
      Dir.mktmpdir do |directory|
        files.each do |file|
          path = File.join(directory, file)
          FileUtils.mkdir_p(File.dirname(path))
          File.write(path, '')
        end
        yield directory, Skyward::API::CLI::Serve.watch(directory)
      end
    end

    it 'watches .rb, .rbs and config.ru files, however deep' do
      files = %w[app.rb config.ru Gemfile README.md lib/config.ru lib/todos/todo.rb lib/todos/todo.erb sig/todo.rbs]

      watch(*files) do |_directory, watched|
        assert_equal %w[app.rb config.ru lib/config.ru lib/todos/todo.rb sig/todo.rbs], watched.keys.sort
      end
    end

    it 'leaves out sig/generated, which each reload writes' do
      watch('app.rb', 'sig/generated/skyward.rbs') { |_directory, watched| assert_equal %w[app.rb], watched.keys }
    end

    it "leaves out tmp/, log/, vendor/, node_modules/ and hidden directories, where the app's gems can be installed" do
      files = %w[app.rb tmp/a.rb log/a.rb vendor/bundle/a.rb node_modules/a/a.rb .git/a.rb .bundle/a.rb]

      watch(*files) { |_directory, watched| assert_equal %w[app.rb], watched.keys }
    end

    it "leaves out a file that's gone, such as one removed while it's listed" do
      Dir.mktmpdir do |directory|
        File.symlink(File.join(directory, 'gone.rb'), File.join(directory, 'app.rb'))

        assert_empty Skyward::API::CLI::Serve.watch(directory)
      end
    end

    it "gives each file's modification time" do
      watch('app.rb') do |directory, watched|
        assert_equal({ 'app.rb' => File.mtime(File.join(directory, 'app.rb')) }, watched)
      end
    end
  end

  describe '.unload' do
    let(:fake_loader) do
      Class.new do
        attr_reader :dirs, :calls

        def initialize(dirs, reloading: true)
          @dirs = dirs
          @reloading = reloading
          @calls = []
        end

        def reloading_enabled? = @reloading

        def reload = @calls << :reload

        def setup = @calls << :setup

        def unload = @calls << :unload

        def unregister = @calls << :unregister
      end
    end

    after do
      %i[ServeUnloadTodos ServeUnloadDone ServeUnloadVendored ServeUnloadGone].each do |name|
        Object.send(:remove_const, name) if Object.const_defined?(name)
      end
    end

    def unload(directory = '/app', classes: [], features: [], loaders: [])
      @kept = features
      drop_features = ->(&loaded) { @kept = features.reject(&loaded) }
      Skyward::API::CLI::Serve.unload(directory, classes:, drop_features:, loaders:)
    end

    def defined_in(files)
      Dir.mktmpdir do |tmp|
        directory = File.realpath(tmp)
        files.each do |file, source|
          path = File.join(directory, file)
          FileUtils.mkdir_p(File.dirname(path))
          File.write(path, source)
          require path
          $LOADED_FEATURES.delete(path)
        end
        yield directory
      end
    end

    def api_class
      Class.new(Skyward::API) do
        get '/', returns: :string
        def index = 'Todos'
      end
    end

    def refusal
      yield
      nil
    rescue Skyward::Core::BootError => e
      e.message
    end

    it "refuses an app's Zeitwerk loader without reloading enabled, saying how to fix it" do
      message = refusal { unload(loaders: [fake_loader.new(%w[/app/lib], reloading: false)]) }

      assert_equal "skyward serve can't reload the Zeitwerk loader for /app/lib. Call `loader.enable_reloading` " \
                   'before `loader.setup` in development, then restart skyward serve.',
                   message
    end

    it 'changes nothing when it refuses' do
      features = %w[/app/app.rb]
      loader = fake_loader.new(%w[/app/lib])
      refusal { unload(features:, loaders: [loader, fake_loader.new(%w[/app/admin], reloading: false)]) }

      assert_equal [%w[/app/app.rb], []], [@kept, loader.calls]
    end

    it 'clears the routes, hooks and description of every API class defined in the directory' do
      source = <<~RUBY
        class ServeUnloadTodos < Skyward::API
          description "Things to do."
          before :require_member
          get "/", returns: :string
          def index = "Todos"
        end

        class ServeUnloadDone < ServeUnloadTodos
          get "/done", returns: :string
          def done = "Done"
        end
      RUBY
      defined_in('app.rb' => source) do |directory|
        unload(directory, classes: [ServeUnloadTodos, ServeUnloadDone])

        todos = ServeUnloadTodos

        assert_equal [[], [], nil, []], [todos.routes, todos.hooks, todos.class_description, ServeUnloadDone.routes]
      end
    end

    it 'leaves alone an API class defined under an ignored directory, or outside the directory' do
      source = %(class ServeUnloadVendored < Skyward::API\n  get "/", returns: :string\n  def index = "Todos"\nend\n)
      defined_in('vendor/bundle/vendored.rb' => source) do |directory|
        outside = api_class
        Object.const_set(:ServeUnloadTodos, outside)
        unload(directory, classes: [ServeUnloadVendored, ServeUnloadTodos])

        assert_equal [1, 1], [ServeUnloadVendored.routes.size, ServeUnloadTodos.routes.size]
      end
    end

    it 'leaves alone an API class with no name, or under an anonymous module, which const_source_location refuses' do
      anonymous = api_class
      nested = Module.new.const_set(:Todos, api_class)
      unload(classes: [anonymous, nested])

      assert_equal [1, 1], [anonymous.routes.size, nested.routes.size]
    end

    it 'leaves alone an API class whose constant, or its namespace, is gone, which const_source_location raises for' do
      gone = Object.const_set(:ServeUnloadGone, api_class)
      Object.send(:remove_const, :ServeUnloadGone)
      namespace = Object.const_set(:ServeUnloadGone, Module.new)
      nested = namespace.const_set(:Todos, api_class)
      Object.send(:remove_const, :ServeUnloadGone)
      unload(classes: [gone, nested])

      assert_equal [1, 1], [gone.routes.size, nested.routes.size]
    end

    it "removes the app's data classes, so a renamed one isn't left defined" do
      source = <<~RUBY
        class ServeUnloadTodos < Skyward::API
          Todo = Skyward.data { field :title, :string, description: "What needs doing." }
        end

        ServeUnloadDone = Skyward.data { field :done, :boolean, description: "Whether it's done." }
      RUBY
      defined_in('app.rb' => source) do |directory|
        unload(directory, classes: [ServeUnloadTodos::Todo, ServeUnloadDone])

        assert_equal [false, false],
                     [ServeUnloadTodos.const_defined?(:Todo, false), Object.const_defined?(:ServeUnloadDone)]
      end
    end

    it 'leaves alone a data class whose namespace is waiting to be autoloaded, without loading it' do
      source = <<~RUBY
        module ServeUnloadGone
          Done = Skyward.data { field :done, :boolean, description: "Whether it's done." }
        end
      RUBY
      defined_in('gone.rb' => source) do |directory|
        done = ServeUnloadGone::Done
        Object.send(:remove_const, :ServeUnloadGone)
        Object.autoload(:ServeUnloadGone, File.join(directory, 'gone.rb'))
        unload(directory, classes: [done])

        assert Object.autoload?(:ServeUnloadGone)
      end
    end

    it 'leaves alone a data class defined under an ignored directory' do
      source = "ServeUnloadVendored = Skyward.data { field :id, :integer, description: 'The ID.' }\n"
      defined_in('vendor/bundle/vendored.rb' => source) do |directory|
        unload(directory, classes: [ServeUnloadVendored])

        assert Object.const_defined?(:ServeUnloadVendored)
      end
    end

    it "drops the app's files from the loaded features" do
      features = %w[/app/app.rb /app/lib/todo.rb /gems/rack/lib/rack.rb /application/app.rb]
      unload(features:)

      assert_equal %w[/gems/rack/lib/rack.rb /application/app.rb], @kept
    end

    it 'keeps the features under tmp/, log/, vendor/, node_modules/ and hidden directories' do
      ignored = %w[/app/tmp/a.rb /app/log/a.rb /app/vendor/bundle/a.rb /app/node_modules/a.rb /app/.bundle/a.rb]
      unload(features: ignored)

      assert_equal ignored, @kept
    end

    it "unloads and unregisters a Zeitwerk loader of only the app's directories, so config.ru can set one up again" do
      loader = fake_loader.new(%w[/app /app/lib])
      unload(loaders: [loader])

      assert_equal %i[setup unload unregister], loader.calls
    end

    it 'reloads any other Zeitwerk loader with reloading enabled' do
      loaders = [%w[/app/lib /gems/todos/lib], %w[/app/vendor/bundle/todos/lib], []].map do |dirs|
        fake_loader.new(dirs)
      end
      unload(loaders:)

      assert_equal [[:reload]] * 3, loaders.map(&:calls)
    end

    it 'leaves any other Zeitwerk loader without reloading alone' do
      loader = fake_loader.new(%w[/gems/todos/lib], reloading: false)
      unload(loaders: [loader])

      assert_empty loader.calls
    end
  end
end
