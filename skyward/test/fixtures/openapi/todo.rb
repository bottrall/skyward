# frozen_string_literal: true

class Todo < Skyward::ORM::Record
  table :todos

  field :id, :integer, description: "The todo's id."
  field :title, :string, description: 'What needs doing.'
end
