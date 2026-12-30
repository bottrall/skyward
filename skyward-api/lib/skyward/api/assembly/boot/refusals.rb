# frozen_string_literal: true

module Skyward::API::Assembly::Boot::Refusals
  extend self

  Refusal = Data.define(
    :problem, #: String
    :spots, #: Array[Skyward::Core::Diagnostics::Spot]
    :hint #: String?
  )

  # @rbs problem: String
  # @rbs spots: Array[Skyward::Core::Diagnostics::Spot?]
  # @rbs hint: String?
  # @rbs return: Refusal
  def refused(problem, spots:, hint: nil) = Refusal.new(problem:, spots: spots.compact, hint:)

  # @rbs route: Skyward::API::Endpoints::Route
  # @rbs part: String
  # @rbs return: Skyward::Core::Diagnostics::Spot?
  def in_path(route, part = route.path)
    Skyward::Core::Diagnostics::Spots.string(route.file, route.line, call: route.verb, part:)
  end

  # @rbs label: String
  # @rbs refusal: Refusal
  # @rbs return: String
  def explained(label, refusal)
    excerpt = Skyward::Core::Diagnostics::Excerpt.render(refusal.spots)
    body = [[refusal.problem, excerpt].compact.join("\n\n"), refusal.hint].compact.join("\n")
    lines = body.lines(chomp: true).map { |line| blank_or_excerpt?(line) ? line : "  #{line}" }
    [label, *lines].join("\n")
  end

  private

  # @rbs line: String
  # @rbs return: bool
  def blank_or_excerpt?(line) = line.empty? || line.start_with?(Skyward::Core::Diagnostics::Excerpt::INDENT)
end
