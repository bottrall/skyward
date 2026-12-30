# frozen_string_literal: true

require 'zeitwerk'
require_relative 'namespace'

module Skyward::Core
end

loader = Zeitwerk::Loader.for_gem_extension(Skyward)
loader.inflector.inflect('cli' => 'CLI')
loader.ignore("#{__dir__}/namespace.rb")
loader.ignore("#{__dir__}/core/commands.rb")
loader.setup

dir = __dir__ #: String
Skyward::Core::Signatures.register(File.expand_path('../../sig', dir))

Skyward.extend(Skyward::Core::Functions)
