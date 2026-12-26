# frozen_string_literal: true

module Skyward::ORM::Adapters::SQLite::DecimalCollation
  extend self

  # @rbs left: String
  # @rbs right: String
  # @rbs return: Integer
  def compare(left, right)
    (numbers_first(left) <=> numbers_first(right)) #: Integer
  end

  private

  # @rbs text: String
  # @rbs return: [Integer, BigDecimal | String]
  def numbers_first(text)
    number = Skyward::ORM::Adapters.read_decimal(text)
    number ? [0, number] : [1, text]
  end
end
