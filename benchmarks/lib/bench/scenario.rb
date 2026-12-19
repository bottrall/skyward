# frozen_string_literal: true

# rbs_inline: enabled

module Bench
  Scenario = Data.define(
    :name,           #: String
    :run,            #: ^() -> untyped
    :answer,         #: ^(untyped) -> Hash[Symbol, untyped]
    :expected,       #: Hash[Symbol, untyped]
    :unit,           #: String?
    :per_iteration   #: Integer
  )
end
