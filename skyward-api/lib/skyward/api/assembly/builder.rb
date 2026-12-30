# frozen_string_literal: true

class Skyward::API::Assembly::Builder
  Mount = Data.define(
    :api, #: Skyward::API
    :at #: String
  )

  Static = Data.define(
    :prefix, #: String
    :from, #: String
    :cache_control, #: String
    :fallback #: String?
  )

  RESERVED = %i[body request].freeze #: Array[Symbol]

  # @dynamic mounts
  attr_reader :mounts #: Array[Mount]

  # @dynamic middleware
  attr_reader :middleware #: Array[^(Skyward::API::_RackApp) -> Skyward::API::_RackApp]

  # @dynamic statics
  attr_reader :statics #: Array[Static]

  # @dynamic providers
  attr_reader :providers #: Hash[Symbol, Skyward::API::_Provider & Object]

  # @rbs return: void
  def initialize
    @mounts = []
    @middleware = []
    @statics = []
    @providers = {}
  end

  # @rbs api: Skyward::API
  # @rbs at: String
  # @rbs return: void
  def mount(api, at: '/')
    mounted = api #: top
    case mounted
    when Skyward::API then @mounts = [*@mounts, Mount.new(api: mounted, at:)]
    else raise Skyward::Core::BootError, "mount takes a Skyward::API instance, got #{api.inspect}"
    end
  end

  # @rbs (Skyward::API::_Middleware, *untyped, **untyped) ?{ (?) -> untyped } -> void
  #    | () { (Skyward::API::_RackApp) -> Skyward::API::_RackApp } -> void
  def use(middleware = nil, *args, **kwargs, &block)
    wrap = middleware ? ->(app) { middleware.new(app, *args, **kwargs, &block) } : block
    raise Skyward::Core::BootError, 'use takes a middleware class, or a block that builds one' unless wrap

    @middleware = [*@middleware, wrap]
  end

  # @rbs prefix: String
  # @rbs from: String
  # @rbs cache_control: Skyward::API::Assembly::Builder::CacheControl::directives
  # @rbs fallback: String?
  # @rbs return: void
  def static(prefix, from:, cache_control: { no_cache: true }, fallback: nil)
    directory = File.expand_path(from)
    unless File.directory?(directory)
      raise Skyward::Core::BootError, "static #{prefix.inspect}: no directory at #{directory}"
    end

    problem = Skyward::API::Assembly::Builder::CacheControl.problem(cache_control)
    raise Skyward::Core::BootError, "static #{prefix.inspect}: cache_control: #{problem}" if problem

    page = File.join(directory, fallback) if fallback
    if page && !File.file?(page)
      raise Skyward::Core::BootError, "static #{prefix.inspect}: no file at #{page} to fall back to"
    end

    header = Skyward::API::Assembly::Builder::CacheControl.header(cache_control)
    @statics = [*@statics, Static.new(prefix:, from: directory, cache_control: header, fallback: page)]
  end

  # @rbs name: Symbol
  # @rbs provider: Skyward::API::_Provider & Object
  # @rbs return: void
  def provide(name, provider)
    if RESERVED.include?(name)
      raise Skyward::Core::BootError,
            "provide #{name.inspect}: Skyward API fills `#{name}:` itself, so it can't be provided. " \
            'Provide another name.'
    end
    if @providers.key?(name)
      raise Skyward::Core::BootError, "provide #{name.inspect}: it's already provided. Provide each name once."
    end

    @providers = { **@providers, name => provider }
  end
end
