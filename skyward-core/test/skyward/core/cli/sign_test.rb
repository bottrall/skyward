# frozen_string_literal: true

require 'fileutils'
require 'stringio'
require 'test_helper'
require 'tmpdir'

describe Skyward::Core::CLI::Sign do
  let(:kernel) do
    Class.new do
      attr_reader :aborted

      def abort(message) = @aborted = message
    end.new
  end
  let(:out) { StringIO.new }
  let(:boot) { Skyward::Core::CLI::Boot.new }
  let(:directory) { File.realpath(Dir.mktmpdir) }

  after do
    FileUtils.rm_rf(directory)
    $LOADED_FEATURES.reject! { |feature| feature.start_with?(directory) }
    Object.send(:remove_const, :SIGN_BOOT) if Object.const_defined?(:SIGN_BOOT)
  end

  def sign(files = {}, rbs_inline: '/gems/rbs-inline')
    files.each { |file, source| File.write(File.join(directory, file), source) }
    capture = ->(*) { ['', true] }
    Skyward::Core::CLI::Sign.run(directory, output: out, kernel:, boot:, rbs_inline:, capture:)
  end

  describe '.run' do
    it "fails saying how to install rbs-inline when the bundle doesn't have it" do
      sign({ 'boot.rb' => '' }, rbs_inline: nil)

      assert_equal "skyward: #{Skyward::Core::CLI::Sign::INSTALL}", kernel.aborted
    end

    it 'fails naming the directory when it has neither app.rb nor boot.rb' do
      sign

      assert_equal "skyward: no app.rb or boot.rb in #{directory}. Run skyward where your app's is.", kernel.aborted
    end

    it 'loads app.rb rather than boot.rb, without a database, and writes the signatures' do
      Object.const_set(:SIGN_BOOT, boot)
      sign({ 'app.rb' => 'SIGN_DATABASE = SIGN_BOOT.database?', 'boot.rb' => "raise 'loaded'" })

      assert_equal [false, "Wrote sig/generated\n", true],
                   [SIGN_DATABASE, out.string, File.exist?(File.join(directory, 'sig/generated/skyward.rbs'))]
    ensure
      Object.send(:remove_const, :SIGN_DATABASE)
    end

    it "fails with only the message of an app that doesn't boot" do
      sign({ 'boot.rb' => "raise Skyward::Core::BootError, 'No such table.'\n" })

      assert_equal ['No such table.', ''], [kernel.aborted, out.string]
    end
  end
end
