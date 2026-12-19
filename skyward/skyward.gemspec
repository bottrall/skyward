# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name = 'skyward'
  spec.version = File.read("#{__dir__}/lib/skyward/version.rb")[/VERSION = '(.+)'/, 1]
  spec.authors = ['Jake Bottrall']
  spec.email = ['jakebottrall@gmail.com']

  spec.summary = 'Skyward API and Skyward ORM: typed Ruby apps where an endpoint is a method and a row is a value.'
  spec.homepage = 'https://github.com/bottrall/skyward'
  spec.license = 'MIT'
  spec.required_ruby_version = '>= 3.3'

  spec.metadata['homepage_uri'] = spec.homepage
  spec.metadata['source_code_uri'] = "#{spec.homepage}/tree/main/skyward"
  spec.metadata['changelog_uri'] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata['bug_tracker_uri'] = "#{spec.homepage}/issues"
  spec.metadata['rubygems_mfa_required'] = 'true'

  spec.files = Dir.glob(['lib/**/*.{rb,tt}', 'sig/**/*.rbs', 'README.md', 'LICENSE'], File::FNM_DOTMATCH)
  spec.require_paths = ['lib']

  spec.add_dependency 'skyward-api', "= #{spec.version}"
  spec.add_dependency 'skyward-core', "= #{spec.version}"
  spec.add_dependency 'skyward-orm', "= #{spec.version}"
  spec.add_dependency 'zeitwerk', '~> 2.8'
end
