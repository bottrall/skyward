# frozen_string_literal: true

module Skyward::ORM::Statements::Placeholders
  extend self

  STRING = /'[^']*'/ #: Regexp
  QUOTED_NAME = /"[^"]*"/ #: Regexp
  LINE_COMMENT = /--[^\n]*/ #: Regexp
  BLOCK_COMMENT = %r{/\*.*?\*/}m #: Regexp
  SQL_OWN_OR_MARK = Regexp.union(STRING, QUOTED_NAME, LINE_COMMENT, BLOCK_COMMENT, '?') #: Regexp

  # @rbs sql: String
  # @rbs count: Integer
  # @rbs &: (Integer position) -> String
  # @rbs return: String
  def replace(sql, count)
    marks = 0
    replaced = sql.gsub(SQL_OWN_OR_MARK) { |match| match == '?' ? yield(marks += 1) : match }
    return replaced if marks == count

    raise ArgumentError, "The SQL has #{marks} ?, each taking one value, but was given #{count}"
  end

  # @rbs binds: Array[untyped]
  # @rbs subject: String
  # @rbs return: void
  def require_scalars(binds, subject)
    binds.each.with_index(1) do |bind, index|
      kind = case bind
             when Array then 'an Array'
             when Hash then 'a Hash'
             end
      raise ArgumentError, "#{subject} binds one value to each ?, but value #{index} is #{kind}" if kind
    end
  end
end
