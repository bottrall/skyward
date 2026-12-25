# frozen_string_literal: true

class Skyward::API::Assembly::Builder
  Mount = Data.define(
    :api, #: Skyward::API
    :at, #: String
    :requires #: Symbol?
  )

  Use = Data.define(
    :middleware, #: Skyward::API::_Middleware
    :args, #: Array[untyped]
    :kwargs, #: Hash[Symbol, untyped]
    :block #: (^(?) -> untyped)?
  )

  Static = Data.define(
    :prefix, #: String
    :from, #: String
    :immutable, #: bool
    :fallback_except #: Array[String]?
  )

  # @dynamic mounts
  attr_reader :mounts #: Array[Mount]

  # @dynamic middleware
  attr_reader :middleware #: Array[Use]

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
  # @rbs requires: Symbol?
  # @rbs return: void
  def mount(api, at: '/', requires: nil)
    mounted = api #: top
    case mounted
    when Skyward::API then @mounts = [*@mounts, Mount.new(api: mounted, at:, requires:)]
    else raise Skyward::Core::BootError, "mount takes a Skyward::API instance, got #{api.inspect}"
    end
  end

  # @rbs middleware: Skyward::API::_Middleware
  # @rbs *args: untyped
  # @rbs **kwargs: untyped
  # @rbs &block: ? (?) -> untyped
  # @rbs return: void
  def use(middleware, *args, **kwargs, &block)
    @middleware = [*@middleware, Use.new(middleware:, args:, kwargs:, block:)]
  end

  # @rbs prefix: String
  # @rbs from: String
  # @rbs immutable: bool
  # @rbs fallback_except: Array[String]?
  # @rbs return: void
  def static(prefix, from:, immutable: false, fallback_except: nil)
    directory = File.expand_path(from)
    unless File.directory?(directory)
      raise Skyward::Core::BootError, "static #{prefix.inspect}: no directory at #{directory}"
    end

    if fallback_except && !File.file?(File.join(directory, 'index.html'))
      raise Skyward::Core::BootError, "static #{prefix.inspect}: no index.html in #{directory} to fall back to"
    end

    @statics = [*@statics, Static.new(prefix:, from: directory, immutable:, fallback_except:)]
  end

  # @rbs name: Symbol
  # @rbs provider: Skyward::API::_Provider & Object
  # @rbs return: void
  def provide(name, provider)
    if %i[body request].include?(name)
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
