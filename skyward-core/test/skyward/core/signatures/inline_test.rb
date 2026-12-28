# frozen_string_literal: true

require 'fileutils'
require 'test_helper'
require 'tmpdir'

describe Skyward::Core::Signatures::Inline do
  let(:calls) { [] }

  def write(directory, file, source)
    path = File.join(directory, file)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, source)
  end

  def app(files = {})
    Dir.mktmpdir do |directory|
      files.each { |file, source| write(directory, file, source) }
      yield directory
    end
  end

  def fake_rbs_inline(generates: {}, answer: ['', true])
    lambda do |env, command, chdir|
      calls << [env, command, chdir]
      output = command.find { |arg| arg.start_with?('--output=') }.to_s.delete_prefix('--output=')
      generates.each { |file, source| write(output, file, source) }
      answer
    end
  end

  describe '.run' do
    def run_inline(directory, **answers)
      Skyward::Core::Signatures::Inline.run(
        directory,
        rbs_inline: '/gems/rbs-inline',
        capture: fake_rbs_inline(**answers)
      )
    end

    it "raises BootError with rbs-inline's output when it fails" do
      app('app.rb' => '') do |directory|
        message = "rbs-inline couldn't regenerate sig/generated:\napp.rb: can't read\n"

        assert_raises_with_message(Skyward::Core::BootError, message) do
          run_inline(directory, answer: ["app.rb: can't read\n", false])
        end
      end
    end

    it "runs rbs-inline, opt-in, in the directory, on the app's Ruby, into a scratch directory" do
      files = %w[
        boot.rb app.rb Gemfile modules/notes.rb lib/deep/a.rb db/schema.sql test/a_test.rb spec/a_spec.rb
        vendor/bundle/a.rb tmp/a.rb .bundle/a.rb
      ].to_h { |file| [file, ''] }

      app(files) do |directory|
        run_inline(directory)
        env, (ruby, rbs_inline, output, *paths), chdir = calls.fetch(0)
        scratch = output.delete_prefix('--output=')

        assert_equal [{}, Gem.ruby, '/gems/rbs-inline', %w[app.rb boot.rb lib modules], directory, false],
                     [env, ruby, rbs_inline, paths, chdir, File.exist?(scratch)]
      end
    end

    it 'returns what rbs-inline generates, by its path' do
      app('app.rb' => '') do |directory|
        generates = { 'app.rbs' => 'app', 'todos/todo.rbs' => 'todo' }

        assert_equal generates, run_inline(directory, generates:)
      end
    end
  end

  describe '.source?' do
    it "is whether the path is in the directory, outside what isn't checked" do
      paths = %w[/app/app.rb /app/lib/test/a.rb /app/test/a_test.rb /app/vendor/a.rb /application/a.rb]

      assert_equal(
        [true, true, false, false, false],
        paths.map { |path| Skyward::Core::Signatures::Inline.source?('/app', path) }
      )
    end
  end
end
