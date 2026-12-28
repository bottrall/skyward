# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name = 'skyward-core'
  spec.version = File.read("#{__dir__}/lib/skyward/core/version.rb")[/VERSION = '(.+)'/, 1]
  spec.authors = ['Jake Bottrall']
  spec.email = ['jakebottrall@gmail.com']

  spec.summary = 'What Skyward API and Skyward ORM share: Skyward.data, the skyward command and generated signatures.'
  spec.homepage = 'https://github.com/bottrall/skyward'
  spec.license = 'MIT'
  spec.required_ruby_version = '>= 3.3'

  spec.metadata['homepage_uri'] = spec.homepage
  spec.metadata['source_code_uri'] = "#{spec.homepage}/tree/main/skyward-core"
  spec.metadata['changelog_uri'] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata['bug_tracker_uri'] = "#{spec.homepage}/issues"
  spec.metadata['rubygems_mfa_required'] = 'true'

  spec.files = Dir['lib/**/*.rb', 'sig/**/*.rbs', 'sig/manifest.yaml', 'exe/*', 'README.md', 'LICENSE']
  spec.bindir = 'exe'
  spec.executables = ['skyward']
  spec.require_paths = ['lib']

  spec.add_dependency 'bigdecimal', '>= 3.1'
  spec.add_dependency 'prism', '>= 1.6'
  spec.add_dependency 'rbs', '~> 4.2'
  spec.add_dependency 'zeitwerk', '~> 2.8'
end
