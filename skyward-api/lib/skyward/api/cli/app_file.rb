# frozen_string_literal: true

module Skyward::API::CLI::AppFile
  extend self

  FILE = 'app.rb' #: String

  ASSIGNMENT = 'App = Skyward.app { ... }' #: String

  # @rbs directory: String
  # @rbs output: _Writer
  # @rbs kernel: singleton(Kernel)
  # @rbs boot: Skyward::Core::CLI::Boot
  # @rbs refresh: ^() { () -> untyped } -> untyped
  # @rbs &: (Skyward::API::Assembly::Application) -> String
  # @rbs return: void
  def run(directory, output:, kernel:, boot:, refresh:, &)
    app = boot.without_database { load(directory, refresh:) }
    case app
    when String then kernel.abort(app)
    else output.write(yield app)
    end
  rescue Skyward::Core::BootError => e
    kernel.abort(e.message)
  end

  # @rbs directory: String
  # @rbs refresh: ^() { () -> untyped } -> untyped
  # @rbs return: Skyward::API::Assembly::Application | String
  def load(directory, refresh: ->(&boot) { boot.call })
    path = File.join(directory, FILE)
    unless File.file?(path)
      return "skyward: no #{FILE} in #{directory}. Run skyward where your app's #{FILE} assigns #{ASSIGNMENT}."
    end

    refresh.call { require path }
    assigned || "skyward: #{path} doesn't assign a Skyward app to App. Assign #{ASSIGNMENT}."
  end

  # @rbs return: Skyward::API::Assembly::Application?
  def assigned
    app = Object.const_get(:App) if Object.const_defined?(:App)
    app if app.is_a?(Skyward::API::Assembly::Application)
  end
end
