# frozen_string_literal: true

module Skyward::API::Responses
  Bytes = Data.define(
    :content_type, #: String
    :headers, #: Skyward::API::headers
    :block #: ^(Skyward::API::ByteStream) -> void
  )
end
