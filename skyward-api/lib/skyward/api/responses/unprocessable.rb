# frozen_string_literal: true

module Skyward::API::Responses
  Unprocessable = Data.define(
    :detail, #: String
    :headers #: Skyward::API::headers
  )
end
