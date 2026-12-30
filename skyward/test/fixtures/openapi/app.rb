# frozen_string_literal: true

require 'skyward'
require_relative 'todo'

class TodosAPI < Skyward::API
  get '/', returns: [Todo]
  def index = Todo.where(title: 'Buy milk').to_a
end

Skyward.connect(ENV.fetch('DATABASE_URL'))

App = Skyward.app { |app| app.mount TodosAPI.new, at: '/todos' }
