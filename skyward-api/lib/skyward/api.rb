# frozen_string_literal: true

require 'securerandom'
require 'skyward/core'
require 'zeitwerk'

loader = Zeitwerk::Loader.for_gem_extension(Skyward)
loader.inflector.inflect('api' => 'API', 'cli' => 'CLI', 'openapi' => 'OpenAPI')
loader.ignore("#{__dir__}/api/commands.rb")
loader.setup

dir = __dir__ #: String
Skyward::Core::Signatures.register(File.expand_path('../../sig', dir))

class Skyward::API
  # @rbs! type rack_response = [Integer, Hash[String, untyped], untyped]
  # @rbs! type headers = Hash[String, String | Array[String]]
  # @rbs! type rack = [Integer, headers, untyped]

  extend Endpoints::Declarations
  include Endpoints::Helpers
end

Skyward.extend(Skyward::API::Functions)

Skyward::Core::Signatures.declare do
  app = Skyward::API::CLI::AppFile.assigned
  Skyward::API::Endpoints::Declared.declarations(
    ObjectSpace.each_object(Skyward::API.singleton_class).to_a - [Skyward::API],
    endpoints: app&.endpoints || [],
    providers: app&.providers || {}
  )
end
