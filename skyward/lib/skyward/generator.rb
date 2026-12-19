# frozen_string_literal: true

require 'skyward/core'
require 'zeitwerk'
require_relative 'version'

loader = Zeitwerk::Loader.for_gem_extension(Skyward)
loader.inflector.inflect('cli' => 'CLI')
loader.ignore("#{__dir__}/generator/commands.rb")
loader.ignore("#{__dir__}/version.rb")
loader.setup

module Skyward::Generator
end
