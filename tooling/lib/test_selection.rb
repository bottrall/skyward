# frozen_string_literal: true

require 'rake/file_list'

module TestSelection
  extend self

  COVERAGE_GATE = File.expand_path('coverage_gate', __dir__)

  # @rbs requested: String?
  # @rbs suite: Array[String]
  # @rbs return: Array[String]
  def files(requested, suite) = requested ? requested.split(',') : suite

  # @rbs files: Array[String]
  # @rbs suite: Array[String]
  # @rbs options: String?
  # @rbs return: Array[String]
  def ruby_options(files, suite, options)
    whole_suite = options.nil? && expanded(files) == expanded(suite)
    whole_suite ? ["-r#{COVERAGE_GATE}"] : []
  end

  private

  # @rbs patterns: Array[String]
  # @rbs return: Array[String]
  def expanded(patterns) = Rake::FileList[*patterns].map { |file| File.expand_path(file) }.sort
end
