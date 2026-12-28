# frozen_string_literal: true

require 'bigdecimal'
require 'date'
require 'json'
require 'skyward/core'
require 'zeitwerk'

module Skyward::ORM
end

loader = Zeitwerk::Loader.for_gem_extension(Skyward)
loader.inflector.inflect(
  'orm' => 'ORM', 'sql' => 'SQL', 'sqlite' => 'SQLite', 'postgresql' => 'PostgreSQL', 'cli' => 'CLI'
)
loader.ignore("#{__dir__}/orm/commands.rb")
loader.setup

dir = __dir__ #: String
Skyward::Core::Signatures.register(File.expand_path('../../sig', dir))

Skyward.extend(Skyward::ORM::Functions)

Skyward::Core::Signatures.declare do
  Skyward::ORM::Tables::Declared.declarations(Skyward::ORM::Tables::Loaded.descendants(Skyward::ORM::Record))
end
