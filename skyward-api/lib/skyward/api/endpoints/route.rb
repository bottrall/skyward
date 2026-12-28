# frozen_string_literal: true

module Skyward::API::Endpoints
  Route = Data.define(
    :verb, #: Symbol
    :path, #: String
    :to, #: Symbol?
    :query, #: Array[Skyward::Core::Types::Field]
    :body, #: Skyward::Core::Types::t?
    :returns, #: Array[Skyward::API::Routing::Router::returned]
    :summary, #: String?
    :description, #: String?
    :file, #: String
    :line #: Integer
  )
end
