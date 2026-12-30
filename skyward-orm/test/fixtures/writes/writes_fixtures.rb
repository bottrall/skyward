# frozen_string_literal: true

module WritesFixtures
  class Todo < Skyward::ORM::Record
    table :todos

    field :id, :integer, description: 'The id.'
    field :title, :string, description: 'The title.'
    field :done, :boolean, description: 'Whether it is done.', default: false
  end

  Id = Skyward.data { pick Todo, :id }

  module Writes
    def insert = Todo.insert(title: 'Buy milk')

    def insert! = Todo.insert!(title: 'Buy milk')

    def insert_into_table = Todo.into(Todo).insert(title: 'Buy milk')

    def insert_into_row = Todo.into(Id).insert(title: 'Buy milk')

    def insert_into_row! = Todo.into(Id).insert!(title: 'Buy milk')

    def insert_all = Todo.insert_all([{ title: 'Eggs' }, { title: 'Milk' }])

    def insert_all! = Todo.insert_all!([{ title: 'Eggs' }, { title: 'Milk' }])

    def insert_all_into_table = Todo.into(Todo).insert_all([{ title: 'Eggs' }, { title: 'Milk' }])

    def insert_all_into_row = Todo.into(Id).insert_all([{ title: 'Eggs' }, { title: 'Milk' }])

    def insert_all_into_row! = Todo.into(Id).insert_all!([{ title: 'Eggs' }, { title: 'Milk' }])

    def insert_unless_conflicting = Todo.on_conflict_do_nothing(:title).insert(title: 'Buy milk')

    def insert_into_row_unless_conflicting = Todo.into(Id).on_conflict_do_nothing(:title).insert(title: 'Buy milk')

    def insert_all_into_row_unless_conflicting!
      Todo.into(Id).on_conflict_do_nothing(:title).insert_all!([{ title: 'Eggs' }, { title: 'Milk' }])
    end

    def upsert! = Todo.on_conflict_do_update(:title, set: [:done]).insert!(title: 'Buy milk', done: true)

    def upsert_into_row = Todo.into(Id).on_conflict_do_update(:title, set: [:title]).insert(title: 'Buy milk')

    def update(id) = Todo.where(id:).update(done: true)

    def update!(id) = Todo.where(id:).update!(done: true)

    def update_into_row(id) = Todo.where(id:).into(Id).update(done: true)

    def update_into_table!(id) = Todo.where(id:).into(Todo).update!(done: true)

    def update_into_row_narrowed(id) = Todo.into(Id).where(id:).update(done: true)

    def delete = Todo.where(done: true).delete

    def delete! = Todo.where(done: true).delete!

    def delete_into_row = Todo.where(done: true).into(Id).delete

    def delete_into_table! = Todo.where(done: true).into(Todo).delete!
  end

  module Merges
    def merge = Todo.where(done: false).merge(Todo.order(:id))

    def merge_into_row = Todo.into(Id).merge(Todo.where(done: false))
  end
end
