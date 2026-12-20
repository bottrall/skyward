# frozen_string_literal: true

module Skyward::API::Routing::PercentEncoding
  extend self

  ESCAPE = /%\h\h/ #: Regexp

  # @rbs text: String
  # @rbs return: String
  def decode(text)
    text.b.gsub(ESCAPE) { |escape| escape.delete_prefix('%').hex.chr }.force_encoding(Encoding::UTF_8)
  end
end
