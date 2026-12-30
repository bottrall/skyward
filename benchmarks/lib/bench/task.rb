# frozen_string_literal: true

class Bench::Task < Skyward::ORM::Record
  table :bench_tasks

  field :id, :integer, description: "The task's id."
  field :title, :string, description: 'What needs doing.'
  field :done, :boolean, description: "Whether it's been ticked off."
  field :due_on, nullable(:date), description: 'The day it should be done by.'
  field :created_at, :time, description: 'When it was written down.'
  field :score, :float, description: 'How much it matters.'
end
