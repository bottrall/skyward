# frozen_string_literal: true

require 'tmpdir'

module Skyward::Core::Signatures::Inline
  extend self

  UNCHECKED = %w[test spec vendor tmp].freeze #: Array[String]

  # @rbs directory: String
  # @rbs rbs_inline: String
  # @rbs capture: Skyward::Core::CLI::Executable::capture
  # @rbs return: Hash[String, String]
  def run(directory, rbs_inline:, capture:)
    Dir.mktmpdir('skyward-signatures') do |output|
      log, ok = capture.call({}, [Gem.ruby, rbs_inline, "--output=#{output}", *sources(directory)], directory)
      unless ok
        generated = Skyward::Core::Signatures::GENERATED
        raise Skyward::Core::BootError, "rbs-inline couldn't regenerate #{generated}:\n#{log}"
      end

      Skyward::Core::Signatures::Files.read(output)
    end
  end

  # @rbs directory: String
  # @rbs path: String
  # @rbs return: bool
  def source?(directory, path)
    root = "#{File.expand_path(directory)}/"
    path.start_with?(root) && !UNCHECKED.include?(path.delete_prefix(root).partition('/').first)
  end

  private

  # @rbs directory: String
  # @rbs return: Array[String]
  def sources(directory)
    roots = Dir.glob('*/', base: directory).map { |root| root.delete_suffix('/') } - UNCHECKED
    files = Dir.glob('*.rb', base: directory)
    (files + roots.reject { |root| Dir.glob("#{root}/**/*.rb", base: directory).empty? }).sort
  end
end
