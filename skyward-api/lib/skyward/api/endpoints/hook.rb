# frozen_string_literal: true

module Skyward::API::Endpoints
  Hook = Data.define(
    :name, #: Symbol
    :only, #: Symbol?
    :file, #: String
    :line #: Integer
  )
end
