# frozen_string_literal: true

module Skyward::API::Responses
  Redirect = Data.define(
    :to, #: String
    :status, #: Integer
    :headers #: Hash[String, String]
  )
end
