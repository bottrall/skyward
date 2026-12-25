# frozen_string_literal: true

module Skyward::Core::CLI
  extend self

  REGISTRY = Registry.new #: Registry

  BOOT = Boot.new #: Boot

  # @rbs name: String
  # @rbs description: String
  # @rbs &: (Array[String]) -> void
  # @rbs return: void
  def register(name, description, &) = REGISTRY.register(name, description, &)

  # @rbs paths: Array[String]
  # @rbs return: Array[String]
  def first_per_gem(paths) = paths.uniq { |path| File.basename(File.dirname(path)) }

  # @rbs argv: Array[String]
  # @rbs registry: Registry
  # @rbs output: _Writer
  # @rbs return: Integer
  def run(argv, registry:, output:)
    name, *args = argv
    case name
    when nil, 'help', '--help', '-h'
      output.write(help(registry))
      0
    else
      command = registry.find(name)
      if command
        command.action.call(args)
        0
      else
        output.write("skyward: no command named #{name}\n", help(registry))
        1
      end
    end
  end

  private

  # @rbs registry: Registry
  # @rbs return: String
  def help(registry)
    commands = registry.commands
    width = commands.map { |command| command.name.length }.max || 0
    rows = commands.map { |command| "  #{command.name.ljust(width)}  #{command.description}\n" }
    ["Usage: skyward COMMAND [ARGS]\n", *rows].join
  end
end
