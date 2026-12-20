# frozen_string_literal: true

module Skyward::ORM::Tables::Members
  extend self

  KEYWORDS = %i[keyreq key].freeze #: Array[Symbol]

  # @rbs row: Class
  # @rbs return: Array[Symbol]
  def of(row)
    return row.members if row < Data || row < Struct || row < Skyward::ORM::Record

    row.instance_method(:initialize).parameters.filter_map { |kind, name| name if KEYWORDS.include?(kind) }
  end
end
