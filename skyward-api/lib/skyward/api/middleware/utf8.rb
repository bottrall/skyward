# frozen_string_literal: true

module Skyward::API::Middleware::Utf8
  extend self

  # @rbs text: String
  # @rbs return: String
  def scrub(text) = String.new(text, encoding: Encoding::UTF_8).scrub
end
