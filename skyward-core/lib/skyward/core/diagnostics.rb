# frozen_string_literal: true

module Skyward::Core::Diagnostics
  Spot = Data.define(
    :path, #: String
    :line, #: Integer
    :text, #: String
    :columns #: Range[Integer]?
  )
end
