# frozen_string_literal: true

# rbs_inline: enabled

module Bench
  Result = Data.define(
    :name,         #: String
    :ips,          #: Float
    :stddev,       #: Float
    :unit,         #: String?
    :rate,         #: Float?
    :allocations   #: Float
  )
end
