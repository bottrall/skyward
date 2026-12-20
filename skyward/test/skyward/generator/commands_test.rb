# frozen_string_literal: true

require 'open3'
require 'test_helper'
require 'tmpdir'

describe 'skyward/generator/commands.rb' do
  def skyward(*args, chdir:, env: {}, ruby: [Gem.ruby])
    output, status = Open3.capture2e(env, *ruby, Gem.bin_path('skyward-core', 'skyward'), *args, chdir:)
    [output, status.exitstatus]
  end

  def fake_bundle(directory)
    bin = File.join(directory, 'bin')
    Dir.mkdir(bin)
    File.write(File.join(bin, 'bundle'), "#!/bin/sh\necho \"bundle $1 sees BUNDLE_GEMFILE=$BUNDLE_GEMFILE\"\n")
    File.chmod(0o755, File.join(bin, 'bundle'))
    [bin, ENV.fetch('PATH')].join(File::PATH_SEPARATOR)
  end

  describe 'new' do
    it "writes the app in the directory it's run in" do
      Dir.mktmpdir do |directory|
        _output, status = skyward('new', 'todos', '--skip-bundle', chdir: directory)

        assert_equal [0, true], [status, File.file?(File.join(directory, 'todos', 'app.rb'))]
      end
    end

    it "installs the gems outside the bundle it's run under" do
      Dir.mktmpdir do |directory|
        path = fake_bundle(directory)
        env = {
          'BUNDLE_GEMFILE' => File.expand_path('../../../Gemfile', __dir__),
          'RUBYOPT' => '-rbundler/setup',
          'PATH' => path,
          'BUNDLER_ORIG_PATH' => path
        }
        output, status = skyward('new', 'todos', chdir: directory, env:)

        assert_equal [0, true], [status, output.include?("bundle install sees BUNDLE_GEMFILE=\n")]
      end
    end

    it "installs the gems with the shell's BUNDLE_ variables when run outside a bundle" do
      Dir.mktmpdir do |directory|
        unbundled = ENV.to_h.select { |name, _| name.start_with?('BUNDLE', 'RUBYOPT') }.transform_values { nil }
        env = { **unbundled, 'BUNDLE_GEMFILE' => '/shell/Gemfile', 'PATH' => fake_bundle(directory) }
        ruby = [Gem.ruby, *$LOAD_PATH.map { |path| "-I#{path}" }]
        output, status = skyward('new', 'todos', chdir: directory, env:, ruby:)

        assert_equal [0, true], [status, output.include?("bundle install sees BUNDLE_GEMFILE=/shell/Gemfile\n")]
      end
    end

    it 'fails saying what it takes when given no name' do
      Dir.mktmpdir do |directory|
        output, status = skyward('new', chdir: directory)

        assert_equal [1, true], [status, output.include?('skyward: new takes one NAME')]
      end
    end
  end
end
