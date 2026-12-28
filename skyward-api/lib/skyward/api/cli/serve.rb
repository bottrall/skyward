# frozen_string_literal: true

module Skyward::API::CLI::Serve
  extend self

  RACKUP = "#{__dir__}/serve.ru".freeze #: String

  CONFIG = 'config.ru' #: String

  IGNORED = %w[tmp log vendor node_modules].freeze #: Array[String]

  WATCHED = "{*.rb,*.rbs,#{CONFIG}}".freeze #: String

  # @rbs directory: String
  # @rbs env: Hash[String, String]
  # @rbs falcon: String?
  # @rbs kernel: singleton(Kernel)
  # @rbs return: void
  def run(directory, env:, falcon:, kernel:)
    unless File.file?(File.join(directory, CONFIG))
      return kernel.abort("skyward: no config.ru in #{directory}. Run skyward serve where your app's config.ru is.")
    end

    unless falcon
      return kernel.abort(
        "skyward: Falcon isn't installed. Add `gem \"falcon\"` to the Gemfile and run `bundle install`, " \
        'or run config.ru under any Rack server, such as Puma.'
      )
    end

    kernel.exec(
      { 'RACK_ENV' => env.fetch('RACK_ENV', 'development') },
      Gem.ruby,
      falcon,
      'serve',
      '--bind',
      "http://localhost:#{env.fetch('PORT', '9292')}",
      '--count',
      '1',
      '--config',
      RACKUP,
      chdir: directory
    )
  end

  # @rbs directory: String
  # @rbs build: ^(String config) -> Skyward::API::_RackApp
  # @rbs clock: ^() -> Float
  # @rbs classes: ^() -> Array[Class]
  # @rbs drop_features: ^() { (String feature) -> bool } -> void
  # @rbs loaders: ^() -> Array[Zeitwerk::Loader]
  # @rbs refresh: ^() { () -> Skyward::API::_RackApp } -> Skyward::API::_RackApp
  # @rbs every: ^(Float interval) { () -> void } -> void
  # @rbs return: Reloader
  def reloader(directory, build:, clock:, classes:, drop_features:, loaders:, refresh:, every:)
    reloader = Reloader.new(
      watch: -> { watch(directory) },
      load: lambda do
        unload(directory, classes: classes.call, drop_features:, loaders: loaders.call)
        refresh.call { build.call(File.join(directory, CONFIG)) }
      end,
      clock:
    )
    every.call(Reloader::INTERVAL) { reloader.refresh }
    reloader
  end

  # @rbs directory: String
  # @rbs return: Hash[String, Time]
  def watch(directory)
    roots = Dir.glob('*/', base: directory).map { |root| root.delete_suffix('/') }.reject { |root| ignored?(root) }
    files = Dir.glob([WATCHED, *roots.map { |root| "#{root}/**/#{WATCHED}" }], base: directory)
    own = files.reject { |file| file.start_with?("#{Skyward::Core::Signatures::GENERATED}/") }
    own.to_h { |file| [file, modified(File.join(directory, file))] }.compact
  end

  # @rbs directory: String
  # @rbs classes: Array[Class]
  # @rbs drop_features: ^() { (String feature) -> bool } -> void
  # @rbs loaders: Array[Zeitwerk::Loader]
  # @rbs return: void
  def unload(directory, classes:, drop_features:, loaders:)
    app_loaders, other_loaders = loaders.partition do |loader|
      dirs = loader.dirs
      dirs.any? && dirs.all? { |dir| reloaded?(directory, dir) }
    end
    stuck = app_loaders.find { |loader| !loader.reloading_enabled? }
    if stuck
      raise Skyward::Core::BootError,
            "skyward serve can't reload the Zeitwerk loader for #{stuck.dirs.join(', ')}. Call " \
            '`loader.enable_reloading` before `loader.setup` in development, then restart skyward serve.'
    end

    classes.grep(Skyward::API::Endpoints::Declarations).each do |klass|
      api = klass #: singleton(Skyward::API)
      api.clear_declarations if reloaded_class?(directory, api)
    end
    classes.grep(Skyward::Core::Types::Shape).each { |shape| remove(shape) if reloaded_class?(directory, shape) }
    drop_features.call { |feature| reloaded?(directory, feature) }
    app_loaders.each do |loader|
      loader.setup
      loader.unload
      loader.unregister
    end
    other_loaders.each { |loader| loader.reload if loader.reloading_enabled? }
  end

  private

  # @rbs directory: String
  # @rbs klass: Class
  # @rbs return: bool
  def reloaded_class?(directory, klass)
    name = klass.name
    return false if name.nil? || name.start_with?('#')

    path, _, constant = name.rpartition('::')
    namespace = loaded_namespace(path)
    return false unless namespace&.const_defined?(constant, false)

    location = namespace.const_source_location(constant, false) #: [String, Integer]
    reloaded?(directory, location.first)
  end

  # @rbs path: String
  # @rbs within: Module
  # @rbs return: Module?
  def loaded_namespace(path, within = Object)
    name, _, rest = path.partition('::')
    return within if name.empty?
    return if within.autoload?(name, false) || !within.const_defined?(name, false)

    loaded_namespace(rest, within.const_get(name, false))
  end

  # @rbs klass: Class
  # @rbs return: void
  def remove(klass)
    namespace, _, name = klass.name.to_s.rpartition('::')
    parent = namespace.empty? ? Object : Object.const_get(namespace) #: Module
    parent.__send__(:remove_const, name)
  end

  # @rbs directory: String
  # @rbs path: String
  # @rbs return: bool
  def reloaded?(directory, path)
    return false unless path == directory || path.start_with?("#{directory}/")

    !ignored?(path.delete_prefix(directory).delete_prefix('/').partition('/').first)
  end

  # @rbs path: String
  # @rbs return: Time?
  def modified(path)
    File.mtime(path)
  rescue Errno::ENOENT
    nil
  end

  # @rbs root: String
  # @rbs return: bool
  def ignored?(root) = root.start_with?('.') || IGNORED.include?(root)
end
