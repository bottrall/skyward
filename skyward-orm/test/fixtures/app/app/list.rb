# frozen_string_literal: true

class List < Skyward::ORM::Record
  table :lists

  field :id, :integer, description: 'The id.'
  field :name, :string, description: 'The name.'
end
