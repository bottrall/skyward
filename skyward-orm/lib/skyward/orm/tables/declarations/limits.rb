# frozen_string_literal: true

module Skyward::ORM::Tables::Declarations::Limits
  extend self

  # @rbs field: Skyward::Core::Types::Field
  # @rbs return: Array[Skyward::ORM::Tables::Check]
  def checks(field)
    column = field.name
    quoted = Skyward::ORM::Statements.quote(column)
    { "length(#{quoted})" => field.length, quoted => field.range }.compact.map do |subject, range|
      rule = Skyward::ORM::Tables::SQL.new(expression: rule(subject, range))
      Skyward::ORM::Tables::Check.new(column:, rule:)
    end
  end

  private

  # @rbs subject: String
  # @rbs range: Range[Integer?]
  # @rbs return: String
  def rule(subject, range)
    if range.end.nil? then "#{subject} >= #{range.begin}"
    elsif range.begin.nil? then "#{subject} <= #{range.end}"
    else "#{subject} BETWEEN #{range.begin} AND #{range.end}"
    end
  end
end
