# frozen_string_literal: true

require 'skyward/api'

class Hello < Skyward::API
  Shout = Skyward.data do
    field :shout, :boolean, description: 'Whether to shout.', default: false
  end

  get '/hello/:name', query: Shout, returns: :string, summary: 'Greet someone.'
  def greet(name:, shout:)
    message = "Hello, #{name}"
    shout ? message.upcase : message
  end
end

run(Skyward.app { |app| app.mount Hello.new })
