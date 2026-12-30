# frozen_string_literal: true

class Bench::RoutesAPI < Skyward::API
  Item = Skyward.data do
    field :id, :string, description: "The item's id."
  end

  Part = Skyward.data do
    pick Item, :id
    field :part_id, :string, description: "The part's id."
  end

  Line = Skyward.data do
    pick Item, :id
    field :line_id, :string, description: "The line's id."
  end

  get '/items', returns: [Item]
  post '/items', returns: [Item]
  get '/orders', returns: [Item]
  post '/orders', returns: [Item]
  def list = []

  get '/items/:id', returns: Item
  put '/items/:id', returns: Item
  patch '/items/:id', returns: Item
  delete '/items/:id', returns: Item
  get '/items/:id/parts', returns: Item
  post '/items/:id/parts', returns: Item
  get '/orders/:id', returns: Item
  put '/orders/:id', returns: Item
  patch '/orders/:id', returns: Item
  delete '/orders/:id', returns: Item
  get '/orders/:id/lines', returns: Item
  post '/orders/:id/lines', returns: Item
  def show(id:) = Item.new(id:)

  get '/items/:id/parts/:part_id', returns: Part
  delete '/items/:id/parts/:part_id', returns: Part
  def part(id:, part_id:) = Part.new(id:, part_id:)

  delete '/orders/:id/lines/:line_id', returns: Line
  get '/orders/:id/lines/:line_id', returns: Line
  def line(id:, line_id:) = Line.new(id:, line_id:)
end
