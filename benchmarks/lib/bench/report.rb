# frozen_string_literal: true

# rbs_inline: enabled

module Bench
  Report = Data.define(
    :environment,  #: Hash[Symbol, untyped]
    :results,      #: Array[Bench::Result]
    :skipped       #: Hash[String, String]
  )
end
