# frozen_string_literal: true

# rbs_inline: enabled

require_relative 'boot'

App = Skyward.app(logger: nil) do |app|
  app.mount Bench::TodosAPI.new(todos: Bench::Requests::TODOS), at: '/todos'
  app.mount Bench::RoutesAPI.new
end #: Skyward::API::_RackApp
