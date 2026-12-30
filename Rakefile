# frozen_string_literal: true

require 'bearings/rake'
require 'bundler'
require 'fileutils'
require 'open3'
require 'rubocop/rake_task'
require 'tmpdir'
require_relative 'tooling/lib/rbs_inline_lexer'
require_relative 'tooling/lib/release'
require_relative 'tooling/lib/sig_check'

Bearings::Rake.install(lexers: { 'ruby' => RbsInlineLexer })

GEMS_IN_DEPENDENCY_ORDER = %w[skyward-core skyward-api skyward-orm skyward].freeze
EXAMPLES = %w[examples/todos examples/todos_postgres].freeze
BENCHMARKS = 'benchmarks'
BUNDLES = [*GEMS_IN_DEPENDENCY_ORDER, *EXAMPLES, BENCHMARKS].freeze
TOOLING = 'tooling'

PKG = 'pkg'

REQUESTED_TESTS = ENV.delete('TEST')&.split(',')

def requested_in(dir)
  return unless REQUESTED_TESTS

  prefix = File.expand_path(dir) + File::SEPARATOR
  REQUESTED_TESTS.map { |path| File.directory?(path) ? File.join(path, '**', '*_test.rb') : path }
                 .map { |file| File.expand_path(file) }
                 .filter_map { |path| path.delete_prefix(prefix) if path.start_with?(prefix) }
end

def signature_files(pattern) = Dir[pattern].to_h { |path| [path, File.read(path)] }

def manual_root(dir) = EXAMPLES.include?(dir) ? dir : File.join(dir, 'lib')

SHIPPED_STUBS = %w[skyward-orm/sig/manual/pg.rbs skyward-orm/sig/manual/sqlite3.rbs].freeze

BOOTED = [*EXAMPLES, BENCHMARKS, 'skyward-orm/test/fixtures/writes'].freeze

def write_gem_signatures(dir, output)
  FileUtils.rm_rf(File.expand_path(output, dir))
  FileUtils.mkdir_p(File.expand_path(output, dir))
  sources = Dir.glob('lib/**/*.rb', base: dir)
  sh 'rbs-inline', '--opt-out', "--output=#{output}", *sources, chdir: dir, verbose: false
end

def restore_signatures(pattern, before)
  after = signature_files(pattern)
  rm_f after.keys - before.keys, verbose: false
  before.reject { |path, text| after[path] == text }.each do |path, text|
    mkdir_p File.dirname(path), verbose: false
    File.write(path, text)
  end
end

def write_booted_signatures(dir)
  Bundler.with_unbundled_env { sh 'bundle', 'exec', 'skyward', 'signatures', chdir: dir, verbose: false }
end

def prepare_test_database(dir)
  return {} unless dir == 'examples/todos_postgres'

  url = ENV.fetch('TEST_POSTGRES_URL') do
    abort 'Set TEST_POSTGRES_URL to a PostgreSQL database the tests can empty. CONTRIBUTING.md says how.'
  end
  sh 'bundle', 'exec', 'ruby', '-e', <<~RUBY, url, chdir: dir, verbose: false
    require "pg"
    PG.connect(ARGV.fetch(0)).exec("SET client_min_messages = warning; DROP SCHEMA public CASCADE; CREATE SCHEMA public")
  RUBY
  { 'TEST_DATABASE_URL' => url }
end

test_tasks = [*BUNDLES, TOOLING].filter_map do |dir|
  files = requested_in(dir)
  next if files == []

  desc "Run #{dir}'s tests"
  task "test:#{dir}" do
    arguments = { 'TEST' => files&.join(','), 'TESTOPTS' => ENV.fetch('TESTOPTS', nil) }
    Bundler.with_unbundled_env do
      env = { **arguments, **prepare_test_database(dir) }.compact
      sh env, 'bundle', 'exec', 'rake', 'test', chdir: dir
    end
  end
  "test:#{dir}"
end

desc "Run every gem's, example's and the benchmarks' tests, each in its own bundle, and the tooling's"
task test: test_tasks

desc "Run the benchmarks whose names start with one of BENCH_ARGS's, or every one, in their own bundle"
task :bench do
  env = { 'RUBY_YJIT_ENABLE' => ENV.fetch('RUBY_YJIT_ENABLE', '1') }
  names = ENV.fetch('BENCH_ARGS', '').split
  Bundler.with_unbundled_env do
    sh env, 'bundle', 'exec', 'ruby', 'run.rb', *names, chdir: BENCHMARKS
  end
end

RuboCop::RakeTask.new(:lint) do |t|
  t.options = ['--ignore-parent-exclusion', *ENV.fetch('RUBOCOP_OPTS', '').split]
end

desc "Install each gem's and example's own bundle and the benchmarks', then the gem signatures the collection locks"
task :setup do
  Bundler.with_unbundled_env { BUNDLES.each { |dir| sh 'bundle', 'install', chdir: dir } }
  sh 'rbs collection install'
end

desc 'Generate the RBS signatures of every gem, example and the benchmarks'
task :generate do
  GEMS_IN_DEPENDENCY_ORDER.each { |dir| write_gem_signatures(dir, 'sig/generated') }
  BOOTED.each { |dir| write_booted_signatures(dir) }
end

namespace :generate do
  desc "Watch every gem's Ruby and regenerate RBS files on change"
  task :watch do
    require 'guard'
    require 'guard/commander'

    Guard.start(no_interactions: true)
  end
end

namespace :rbs do
  desc 'Fail if rbs_collection.lock.yaml is out of date with rbs_collection.yaml or Gemfile.lock'
  task :collection_check do
    before = File.read('rbs_collection.lock.yaml')
    sh 'rbs collection update', verbose: false
    after = File.read('rbs_collection.lock.yaml')
    next if before == after

    File.write('rbs_collection.lock.yaml', before)
    abort 'rbs_collection.lock.yaml is out of date; run `bin/setup` and commit the result'
  end

  desc "Fail if any gem's, example's or the benchmarks' sig/generated is out of date with its Ruby"
  task :check do
    GEMS_IN_DEPENDENCY_ORDER.each do |gem|
      Dir.mktmpdir('rbs-check') do |dir|
        write_gem_signatures(gem, dir)
        sh "diff -ruN #{gem}/sig/generated #{dir}" do |ok, _|
          abort "#{gem}/sig/generated is out of date; run bin/generate and commit the result" unless ok
        end
      end
    end
    BOOTED.each do |dir|
      pattern = "#{dir}/sig/generated/**/*.rbs"
      before = signature_files(pattern)
      begin
        write_booted_signatures(dir)
        after = signature_files(pattern)
      ensure
        restore_signatures(pattern, before)
      end
      abort "#{dir}/sig/generated is out of date; run bin/generate and commit the result" unless before == after
    end
  end

  desc "Fail if a sig/manual file has no counterpart in its bundle's Ruby (a file or a Zeitwerk namespace directory)"
  task :lint_manual do
    stale = BUNDLES.flat_map do |dir|
      orphans = Dir.glob('sig/manual/**/*.rbs', base: dir).reject do |file|
        source = File.join(manual_root(dir), file.delete_prefix('sig/manual/').delete_suffix('.rbs'))
        File.exist?("#{source}.rb") || Dir.exist?(source)
      end
      orphans.map { |file| File.join(dir, file) }
    end - SHIPPED_STUBS
    abort "sig/manual files without a Ruby counterpart: #{stale.join(', ')}" unless stale.empty?
  end

  desc "Fail if a `Data.define` class in a bundle's sig/ is declared again anywhere in that sig/"
  task :lint_data do
    offences = BUNDLES.flat_map do |dir|
      files = signature_files("#{dir}/sig/**/*.rbs").except("#{dir}/sig/generated/skyward.rbs")
      SigCheck.reopened_data_classes(files)
    end
    abort offences.join("\n") unless offences.empty?
  end

  desc "Fail if a bundle's sig/generated has a parameter `untyped` although its # @rbs tag gives it a type"
  task :lint_tags do
    offences = BUNDLES.flat_map do |dir|
      SigCheck.untyped_tagged_parameters(signature_files("#{dir}/sig/generated/**/*.rbs"))
    end
    abort offences.join("\n") unless offences.empty?
  end

  desc 'Fail if a signature a gem ships names a type that only its sig/_private declares'
  task :validate_shipped do
    require 'steep'

    steepfile = Pathname('Steepfile').expand_path
    project = Steep::Project.new(steepfile_path: steepfile)
    Steep::Project::DSL.parse(project, steepfile.read, filename: steepfile.to_s)
    errors = GEMS_IN_DEPENDENCY_ORDER.flat_map do |gem|
      target = project.targets.find { |candidate| candidate.signature_pattern.patterns.include?("#{gem}/sig/manual") }
      SigCheck.shipped_errors(target.new_env_loader, %W[#{gem}/sig/generated #{gem}/sig/manual])
    end
    next if errors.empty?

    abort [
      *errors,
      'A project that installs the gem loads sig/generated and sig/manual, not sig/_private: declare the type ' \
      'in sig/manual, as an interface of the methods used, an empty module when a signature extends or ' \
      'includes it, or an empty class when one inherits from it'
    ].join("\n")
  end
end

namespace :steep do
  desc 'Type-check every gem with Steep'
  task :check do
    sh "steep check --no-daemon #{ENV.fetch('STEEP_OPTS', '')}".strip
  end
end

namespace :examples do
  desc "Run skyward check in each example's own bundle, as an app's CI does"
  task :check do
    Bundler.with_unbundled_env do
      EXAMPLES.each do |dir|
        sh 'bundle', 'exec', 'rbs', 'collection', 'install', '--frozen', chdir: dir
        sh 'bundle', 'exec', 'skyward', 'check', chdir: dir
      end
    end
  end
end

desc 'Check the RBS signatures and collection are current, lint the signatures, run Steep, then run each ' \
     "example's skyward check"
task typecheck: %w[
  rbs:check rbs:collection_check rbs:lint_manual rbs:lint_data rbs:lint_tags rbs:validate_shipped steep:check
  examples:check
]

desc "Build every gem into #{PKG}/, install them into an empty GEM_HOME, load them and run skyward, then check " \
     'the app skyward new writes passes its own bin/ci, as a user would'
task :build do
  stale = GEMS_IN_DEPENDENCY_ORDER.reject { |gem| FileUtils.identical?('LICENSE', "#{gem}/LICENSE") }
  abort "#{stale.map { |gem| "#{gem}/LICENSE" }.join(', ')}: out of date with LICENSE; copy it over" unless stale.empty?

  FileUtils.rm_rf(PKG)
  FileUtils.mkdir_p(PKG)
  GEMS_IN_DEPENDENCY_ORDER.each do |gem|
    sh 'gem', 'build', '--quiet', "#{gem}.gemspec", chdir: gem
    FileUtils.mv(Dir["#{gem}/#{gem}-[0-9]*.gem"], PKG)
  end

  Dir.mktmpdir('skyward-gems') do |home|
    env = { 'GEM_HOME' => home, 'GEM_PATH' => home }
    skyward = File.join(home, 'bin', 'skyward')
    Bundler.with_unbundled_env do
      GEMS_IN_DEPENDENCY_ORDER.each do |gem|
        sh env, 'gem', 'install', '--no-document', *Dir["#{PKG}/#{gem}-[0-9]*.gem"]
      end
      load_every_file = <<~RUBY
        require "skyward"
        require "skyward/generator"
        Zeitwerk::Loader.eager_load_all
        puts "Installed and loaded skyward \#{Skyward::VERSION} from #{PKG}/"
      RUBY
      sh env, Gem.ruby, '-e', load_every_file
      output, status = Open3.capture2e(env, skyward)
      puts output
      usage = output.start_with?("Usage: skyward COMMAND [ARGS]\n")
      abort "The installed skyward didn't exit 0 and print its usage" unless status.success? && usage
      Dir.mktmpdir('skyward-new') do |apps|
        sh env, skyward, 'new', 'demo', chdir: apps
        sh env, 'bin/ci', chdir: File.join(apps, 'demo')
      end
    end
  end
end

desc "Update every lockfile (the dev bundle's, each gem's, each example's and the benchmarks') after a version change"
task :lock do
  Bundler.with_unbundled_env { ['.', *BUNDLES].each { |dir| sh 'bundle', 'lock', chdir: dir } }
end

namespace :release do
  desc "Fail unless every gem's version matches TAG (vX.Y.Z), the release being published"
  task :verify, [:tag] do |_task, args|
    tag = args[:tag] || abort('Usage: rake release:verify[vX.Y.Z]')
    shared = Release.shared(Release::VERSION_FILES.map { |file| File.read(file) })
    abort "The gems' versions disagree: #{Release::VERSION_FILES.join(', ')}" unless shared
    abort "#{tag} doesn't match the gems' version, #{shared}" unless tag == "v#{shared}"
  end
end
