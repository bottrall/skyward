# frozen_string_literal: true

# rbs_inline: enabled

module Bench::Runner
  extend self

  # @rbs names: Array[String]
  # @rbs scenario_names: Array[String]
  # @rbs postgres_url: String?
  # @rbs environment: Hash[Symbol, untyped]
  # @rbs scratch: String
  # @rbs run: ^(String group, String comma_separated_names, String? results_path) -> bool
  # @rbs say: ^(String) -> void
  # @rbs return: Bench::Report | String
  def call(names, scenario_names:, postgres_url:, environment:, scratch:, run:, say:)
    unmatched = Bench::Groups.unmatched(names, scenario_names)
    return "No benchmark's name starts with #{unmatched.join(' or ')}" unless unmatched.empty?

    groups = Bench::Groups.selected(names)
    skipped = Bench::Groups.skipped(groups, postgres_url)
    skipped.each { |group, reason| say.call("Skipping #{group}: #{reason}") }
    running = groups - skipped.keys
    joined = names.join(',')
    checked = running.map { |group| run.call(group, joined, nil) }
    return "A scenario's check failed, so nothing was timed" unless checked.all?

    outputs = running.map do |group|
      output = File.join(scratch, "#{group}.json")
      return "#{group} failed while it was timed" unless run.call(group, joined, output)

      JSON.parse(File.read(output), symbolize_names: true)
    end
    report(outputs, environment, skipped)
  end

  # @rbs outputs: Array[Hash[Symbol, untyped]]
  # @rbs environment: Hash[Symbol, untyped]
  # @rbs skipped: Hash[String, String]
  # @rbs return: Bench::Report
  def report(outputs, environment, skipped)
    results = outputs.flat_map { |output| output.fetch(:results) } #: Array[Hash[Symbol, untyped]]
    Bench::Report.new(
      environment: environment.merge(*outputs.map { |output| output.fetch(:versions) }),
      results: results.map { |fields| result(fields) },
      skipped:
    )
  end

  # @rbs fields: Hash[Symbol, untyped]
  # @rbs return: Bench::Result
  def result(fields)
    Bench::Result.new(
      name: fields.fetch(:name),
      ips: fields.fetch(:ips),
      stddev: fields.fetch(:stddev),
      unit: fields.fetch(:unit),
      rate: fields.fetch(:rate),
      allocations: fields.fetch(:allocations)
    )
  end
end
