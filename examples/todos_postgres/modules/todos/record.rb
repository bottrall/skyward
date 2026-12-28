# frozen_string_literal: true

class Todos::Record < Skyward::ORM::Record
  table :todos

  field :id, :integer, description: "The todo's id."
  field(
    :list_id,
    nullable(:integer),
    description: 'The list it belongs to.',
    references: Lists::Record,
    on_delete: :cascade
  )
  field :title, :string, description: 'What needs doing.', length: 1..200, example: 'Buy milk'
  field :priority, enum(:low, :normal, :high), description: 'How soon it matters.', default: :normal
  field :due_on, nullable(:date), description: 'The day it should be done by.'
  field :done, :boolean, description: "Whether it's been ticked off.", default: false

  index :list_id, :done
end
