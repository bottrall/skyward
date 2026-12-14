# frozen_string_literal: true

module Skyward::API::Test
  extend self

  # @rbs app: Skyward::API::_RackApp
  # @rbs return: Client
  def client(app) = Client.new(app)
end
