# frozen_string_literal: true

module Skyward::API::CLI::AppFile
  extend self

  FILE = 'app.rb' #: String

  ASSIGNMENT = 'App = Skyward.app { ... }' #: String

  # @rbs directory: String
  # @rbs output: _Writer
  # @rbs kernel: singleton(Kernel)
  # @rbs generate: ^() -> String?
  # @rbs &: (Skyward::API::Assembly::Application) -> String
  # @rbs return: void
  def run(directory, output:, kernel:, generate:, &)
    app = load(directory, generate)
    case app
    when String then kernel.abort(app)
    else output.write(yield app)
    end
  # Booting the app raises it, and so can what's made from the app, such as
  # an OpenAPI document with two operations of one ID.
  rescue Skyward::Core::BootError => e
    kernel.abort(e.message)
  end

  # @rbs directory: String
  # @rbs generate: ^() -> String?
  # @rbs return: Skyward::API::Assembly::Application | String
  def load(directory, generate)
    path = File.join(directory, FILE)
    unless File.file?(path)
      return "skyward: no #{FILE} in #{directory}. Run skyward where your app's #{FILE} assigns #{ASSIGNMENT}."
    end

    failure = generate.call
    return failure if failure

    require path
    app = Object.const_get(:App) if Object.const_defined?(:App)
    return app if app.is_a?(Skyward::API::Assembly::Application)

    "skyward: #{path} doesn't assign a Skyward app to App. Assign #{ASSIGNMENT}."
  end
end
