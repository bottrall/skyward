# frozen_string_literal: true

# rbs_inline: enabled

module Bench::Environment
  extend self

  # @rbs commit: String
  # @rbs ruby: String
  # @rbs cpuinfo: String?
  # @rbs return: Hash[Symbol, untyped]
  def describe(commit:, ruby:, cpuinfo:)
    {
      skyward: Skyward::Core::VERSION,
      commit:,
      ruby:,
      yjit: ruby.include?('+YJIT'),
      cpu: cpuinfo&.slice(/^model name\s*:\s*(.+)$/, 1),
      sqlite: nil,
      postgresql: nil
    }
  end
end
