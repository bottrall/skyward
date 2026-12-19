# frozen_string_literal: true

module Skyward::Core::CLI::Executable
  extend self

  # @rbs! type capture = ^(Hash[String, String] env, Array[String] command, String chdir) -> [String, bool]

  CAPTURE = lambda do |env, command, chdir|
    output = IO.popen(env, command, chdir:, err: [:child, 1], &:read)
    status = Process.last_status #: Process::Status
    [output, status.success? || false]
  end #: capture

  # @rbs name: String
  # @rbs feature: String
  # @rbs return: String?
  def find(name, feature: name)
    Gem.bin_path(name, name) unless Gem.find_files("#{feature}.rb").empty?
  end
end
