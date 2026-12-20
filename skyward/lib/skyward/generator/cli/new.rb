# frozen_string_literal: true

require 'fileutils'

module Skyward::Generator::CLI::New
  extend self

  SKIP_BUNDLE = '--skip-bundle' #: String

  NAME = /\A[a-z][a-z0-9_]*\z/ #: Regexp

  # @rbs args: Array[String]
  # @rbs directory: String
  # @rbs env: Hash[String, String]
  # @rbs output: _Writer
  # @rbs kernel: singleton(Kernel)
  # @rbs return: void
  def run(args, directory:, env:, output:, kernel:)
    names = args - [SKIP_BUNDLE]
    problem = problem(names, directory)
    return kernel.abort(problem) if problem

    name = names.fetch(0)
    app = File.join(directory, name)
    Template.files(name).each do |path, content|
      file = File.join(app, path)
      FileUtils.mkdir_p(File.dirname(file))
      File.write(file, content)
      File.chmod(0o755, file) if path.start_with?('bin/')
      output.write("Wrote #{File.join(name, path)}\n")
    end
    unless args.include?(SKIP_BUNDLE) || kernel.system(env, 'bundle', 'install', chdir: app, unsetenv_others: true)
      return kernel.abort("skyward: bundle install failed in #{name}. Fix what it printed, then run bin/setup there.")
    end

    output.write("Next: cd #{name} && bin/setup\n")
  end

  # @rbs bundled: bool
  # @rbs unbundled: ^() -> Hash[String, String]
  # @rbs env: Hash[String, String]
  # @rbs return: Hash[String, String]
  def install_env(bundled:, unbundled:, env:) = bundled ? unbundled.call : env

  private

  # @rbs names: Array[String]
  # @rbs directory: String
  # @rbs return: String?
  def problem(names, directory)
    name = names.first
    unless name && names.size == 1
      return "skyward: new takes one NAME, the app's directory.\nUsage: skyward new NAME [#{SKIP_BUNDLE}]"
    end
    unless name.match?(NAME)
      return "skyward: #{name} can't name an app. Use lowercase letters, digits and underscores, " \
             'starting with a letter, as in my_app.'
    end

    app = File.join(directory, name)
    "skyward: #{name} already exists and isn't an empty directory." if File.exist?(app) && !Dir.empty?(app)
  end
end
