# frozen_string_literal: true

class Todo < Skyward::ORM::Record
  table :todos

  field :id, :integer, description: 'The id.'
  field :list_id, :integer, description: 'The list it belongs to.', references: List, on_delete: :cascade
  field :title, :string, description: 'The title.', length: 1..200
  field :priority, enum(:low, :normal, :high), description: 'The priority.', default: :normal
  field :due_on, nullable(:date), description: 'The day it is due.'
  field :done, :boolean, description: 'Whether it is done.', default: false
  field :created_at, :time, description: 'When it was created.', default: Skyward.sql('CURRENT_TIMESTAMP')

  index :list_id, :done
end
