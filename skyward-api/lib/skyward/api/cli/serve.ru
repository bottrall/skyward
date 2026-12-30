# frozen_string_literal: true

require 'skyward/api'

registered_loaders = -> { Zeitwerk::Registry.loaders.enum_for(:each).to_a }

run Skyward::API::CLI::Serve.reloader(
  Dir.pwd,
  build: ->(config) { Rack::Builder.parse_file(config) },
  clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) },
  classes: -> { ObjectSpace.each_object(Class).to_a },
  drop_features: ->(&loaded) { $LOADED_FEATURES.reject!(&loaded) },
  loaders: registered_loaders,
  refresh: ->(&load) { Skyward::Core::Signatures.refresh(Dir.pwd, &load) },
  every: lambda do |interval, &tick|
    Thread.new do
      loop do
        sleep(interval)
        tick.call
      end
    end
  end
)
