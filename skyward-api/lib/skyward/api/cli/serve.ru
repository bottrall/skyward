# frozen_string_literal: true

require 'skyward/api'

rbs_inline = Skyward::Core::CLI::Executable.find('rbs-inline', feature: 'rbs/inline')

capture = Skyward::Core::CLI::Executable::CAPTURE
generate = rbs_inline && -> { Skyward::Core::Signatures::Inline.generate(Dir.pwd, rbs_inline:, capture:) }
registered_loaders = -> { Zeitwerk::Registry.loaders.enum_for(:each).to_a }

run Skyward::API::CLI::Serve.reloader(
  Dir.pwd,
  build: ->(config) { Rack::Builder.parse_file(config) },
  clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) },
  apis: -> { ObjectSpace.each_object(Skyward::API.singleton_class).to_a },
  drop_features: ->(&loaded) { $LOADED_FEATURES.reject!(&loaded) },
  loaders: registered_loaders,
  generate:,
  every: lambda do |interval, &tick|
    Thread.new do
      loop do
        sleep(interval)
        tick.call
      end
    end
  end
)
