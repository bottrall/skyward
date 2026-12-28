# frozen_string_literal: true

module Skyward::API::Endpoints::Keywords
  extend self

  KINDS = %i[keyreq key].freeze #: Array[Symbol]

  # @rbs method: Method | UnboundMethod
  # @rbs return: Array[Symbol]
  def of(method) = method.parameters.filter_map { |kind, name| name if KINDS.include?(kind) }
end
