# frozen_string_literal: true

class Lists::Record < Skyward::ORM::Record
  table :lists

  field :id, :integer, description: "The list's id."
  field :name, :string, description: 'What the list is called.'
end
