# frozen_string_literal: true

require 'test_helper'
require 'tmpdir'

describe Skyward::API::Assembly::Builder do
  let(:builder) { Skyward::API::Assembly::Builder.new }
  let(:todos) { Class.new(Skyward::API).new }

  def mount(api, at:) = Skyward::API::Assembly::Builder::Mount.new(api:, at:)

  describe '#mount' do
    it 'raises a BootError for anything but an API object, which a caller Steep has not checked can pass' do
      api_class = Class.new(Skyward::API)

      assert_raises_with_message(
        Skyward::Core::BootError,
        "mount takes a Skyward::API instance, got #{api_class.inspect}"
      ) do
        builder.mount api_class
      end
    end

    it 'mounts at / by default' do
      builder.mount todos

      assert_equal [mount(todos, at: '/')], builder.mounts
    end

    it 'mounts at the prefix given' do
      builder.mount todos, at: '/todos'

      assert_equal [mount(todos, at: '/todos')], builder.mounts
    end

    it 'mounts one object at several prefixes, in order' do
      builder.mount todos, at: '/todos'
      builder.mount todos, at: '/tasks'

      assert_equal [mount(todos, at: '/todos'), mount(todos, at: '/tasks')], builder.mounts
    end

    it 'raises a FrozenError once the builder is frozen' do
      builder.freeze

      assert_raises(FrozenError) { builder.mount todos }
    end
  end

  describe '#use' do
    let(:middleware) do
      Class.new do
        attr_reader :given

        def initialize(*args, **kwargs, &block)
          @given = [args, kwargs, block]
        end
      end
    end

    def built = builder.middleware.map { |wrap| wrap.call(:next_app).given }

    it 'raises a BootError given neither a class nor a block' do
      assert_raises_with_message(
        Skyward::Core::BootError,
        'use takes a middleware class, or a block that builds one'
      ) { builder.use }
    end

    it 'builds each class around the next app with its arguments and block, in order' do
      block = proc { :configured }
      builder.use middleware, '/assets', max_age: 60, &block
      builder.use middleware

      assert_equal [[[:next_app, '/assets'], { max_age: 60 }, block], [[:next_app], {}, nil]], built
    end

    it 'builds around the next app with the block when given no class' do
      builder.use { |next_app| middleware.new(next_app, max_age: 60) }

      assert_equal [[[:next_app], { max_age: 60 }, nil]], built
    end

    it 'raises a FrozenError once the builder is frozen' do
      builder.freeze

      assert_raises(FrozenError) { builder.use middleware }
    end
  end

  describe '#static' do
    let(:root) { Dir.mktmpdir }
    let(:public_dir) { File.join(root, 'public') }

    before do
      Dir.mkdir(public_dir)
      Dir.mkdir(File.join(root, 'assets'))
    end

    after { FileUtils.remove_entry(root) }

    def static(prefix, from, cache_control: 'no-cache', fallback: nil)
      Skyward::API::Assembly::Builder::Static.new(prefix:, from:, cache_control:, fallback:)
    end

    it "raises a BootError when the directory doesn't exist" do
      missing = File.join(root, 'missing')

      assert_raises_with_message(Skyward::Core::BootError, %(static "/": no directory at #{missing})) do
        builder.static '/', from: missing
      end
    end

    it "raises a BootError naming what's wrong with cache_control" do
      assert_raises_with_message(
        Skyward::Core::BootError,
        'static "/": cache_control: private: contradicts public:. Keep only one of them.'
      ) { builder.static '/', from: root, cache_control: { public: true, private: true } }
    end

    it "raises a BootError when the directory doesn't have the file to fall back to" do
      missing = File.join(public_dir, 'index.html')

      assert_raises_with_message(
        Skyward::Core::BootError, %(static "/": no file at #{missing} to fall back to)
      ) { builder.static '/', from: public_dir, fallback: 'index.html' }
    end

    it 'resolves from against the current directory' do
      expected = Dir.chdir(root) do
        builder.static '/', from: 'public'
        [static('/', File.join(Dir.pwd, 'public'))]
      end

      assert_equal expected, builder.statics
    end

    it 'keeps the file to fall back to, found in the directory' do
      page = File.join(public_dir, 'app.html')
      File.write(page, '<h1>Home</h1>')
      builder.static '/', from: public_dir, fallback: 'app.html'

      assert_equal [static('/', public_dir, fallback: page)], builder.statics
    end

    it "keeps statics in the order they're declared" do
      builder.static '/', from: public_dir
      builder.static '/', from: File.join(root, 'assets')

      assert_equal [static('/', public_dir), static('/', File.join(root, 'assets'))], builder.statics
    end

    it 'keeps cache_control as the header it makes' do
      builder.static '/', from: root, cache_control: { public: true, max_age: 60 }

      assert_equal [static('/', root, cache_control: 'public, max-age=60')], builder.statics
    end

    it 'raises a FrozenError once the builder is frozen' do
      builder.freeze

      assert_raises(FrozenError) { builder.static '/', from: root }
    end
  end

  describe '#provide' do
    let(:current_user) { ->(_request) { :ada } }
    let(:tenant) { ->(_request) { 'acme' } }

    %i[body request].each do |name|
      it "raises a BootError for #{name}, which Skyward API fills itself" do
        expected = "provide :#{name}: Skyward API fills `#{name}:` itself, so it can't be provided. " \
                   'Provide another name.'

        assert_raises_with_message(Skyward::Core::BootError, expected) { builder.provide name, current_user }
      end
    end

    it "raises a BootError for a name that's already provided" do
      builder.provide :current_user, current_user

      assert_raises_with_message(
        Skyward::Core::BootError,
        "provide :current_user: it's already provided. Provide each name once."
      ) do
        builder.provide :current_user, tenant
      end
    end

    it 'keeps each provider by its name' do
      builder.provide :current_user, current_user
      builder.provide :tenant, tenant

      assert_equal({ current_user:, tenant: }, builder.providers)
    end

    it 'raises a FrozenError once the builder is frozen' do
      builder.freeze

      assert_raises(FrozenError) { builder.provide :current_user, current_user }
    end
  end
end
