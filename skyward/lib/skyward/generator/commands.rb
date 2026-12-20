# frozen_string_literal: true

require 'skyward/generator'

Skyward::Core::CLI.register(
  'new',
  'Write a new app in NAME/ and install its gems, unless given --skip-bundle'
) do |args|
  new = Skyward::Generator::CLI::New
  env = new.install_env(bundled: !defined?(Bundler).nil?, unbundled: -> { Bundler.unbundled_env }, env: ENV.to_h)
  new.run(args, directory: Dir.pwd, env:, output: $stdout, kernel: Kernel)
end
