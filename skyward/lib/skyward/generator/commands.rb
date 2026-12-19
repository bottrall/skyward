# frozen_string_literal: true

require 'skyward/generator'

Skyward::Core::CLI.register(
  'new',
  'Write a new app in NAME/ and install its gems, unless given --skip-bundle'
) do |args|
  env = defined?(Bundler) ? Bundler.unbundled_env : ENV.to_h
  Skyward::Generator::CLI::New.run(args, directory: Dir.pwd, env:, output: $stdout, kernel: Kernel)
end
