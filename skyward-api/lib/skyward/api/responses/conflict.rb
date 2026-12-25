# frozen_string_literal: true

module Skyward::API::Responses
  Conflict = Data.define(
    :detail, #: String
    :headers #: Skyward::API::headers
  )
end
