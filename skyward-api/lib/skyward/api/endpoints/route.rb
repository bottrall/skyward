# frozen_string_literal: true

module Skyward::API::Endpoints
  Route = Data.define(
    :verb, #: Symbol
    :path, #: String
    :to, #: Symbol
    :summary, #: String?
    :description, #: String?
    :file, #: String?
    :line #: Integer?
  )
end
