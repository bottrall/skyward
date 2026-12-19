# frozen_string_literal: true

module Skyward::API::Responses
  BadRequest = Data.define(
    :detail, #: String
    :headers #: Hash[String, String]
  )
end
