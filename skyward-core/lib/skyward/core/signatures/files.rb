# frozen_string_literal: true

require 'fileutils'

module Skyward::Core::Signatures::Files
  extend self

  # @rbs directory: String
  # @rbs return: Hash[String, String]
  def read(directory)
    Dir.glob('**/*.rbs', base: directory).to_h { |file| [file, File.read(File.join(directory, file))] }
  end

  # @rbs directory: String
  # @rbs files: Hash[String, String]
  # @rbs return: void
  def write(directory, files)
    current = read(directory)
    files.reject { |file, source| current[file] == source }.each do |file, source|
      path = File.join(directory, file)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, source)
    end
    (current.keys - files.keys).each { |file| File.delete(File.join(directory, file)) }
    Dir.glob('**/*/', base: directory).sort.reverse_each do |dir|
      path = File.join(directory, dir)
      Dir.rmdir(path) if Dir.empty?(path)
    end
  end
end
