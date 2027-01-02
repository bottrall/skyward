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
    def insert = Todo.insert(title: 'Buy milk').run

    def insert! = Todo.insert(title: 'Buy milk').run!

    def insert_returning_table = Todo.insert(title: 'Buy milk').returning.run

    def insert_returning_row = Todo.insert(title: 'Buy milk').returning(Id).run

    def insert_returning_row! = Todo.insert(title: 'Buy milk').returning(Id).run!

    def insert_all = Todo.insert_all([{ title: 'Eggs' }, { title: 'Milk' }]).run

    def insert_all! = Todo.insert_all([{ title: 'Eggs' }, { title: 'Milk' }]).run!

    def insert_all_returning_table = Todo.insert_all([{ title: 'Eggs' }, { title: 'Milk' }]).returning.run

    def insert_all_returning_row = Todo.insert_all([{ title: 'Eggs' }, { title: 'Milk' }]).returning(Id).run

    def insert_all_returning_row! = Todo.insert_all([{ title: 'Eggs' }, { title: 'Milk' }]).returning(Id).run!

    def insert_unless_conflicting = Todo.insert(title: 'Buy milk').on_conflict_do_nothing(:title).run

    def insert_unless_conflicting_returning_table
      Todo.insert(title: 'Buy milk').on_conflict_do_nothing(:title).returning.run
    end

    def insert_unless_conflicting_returning_row
      Todo.insert(title: 'Buy milk').on_conflict_do_nothing(:title).returning(Id).run
    end

    def insert_all_unless_conflicting_returning_row!
      Todo.insert_all([{ title: 'Eggs' }, { title: 'Milk' }]).on_conflict_do_nothing(:title).returning(Id).run!
    end

    def upsert! = Todo.insert(title: 'Buy milk', done: true).on_conflict_do_update(:title, set: [:done]).run!

    def upsert_returning_row
      Todo.insert(title: 'Buy milk').on_conflict_do_update(:title, set: [:title]).returning(Id).run
    end

    def update(id) = Todo.where(id:).update(done: true).run

    def update!(id) = Todo.where(id:).update(done: true).run!

    def update_returning_row(id) = Todo.where(id:).update(done: true).returning(Id).run

    def update_returning_table!(id) = Todo.where(id:).update(done: true).returning.run!

    def update_each = Todo.update_each([{ id: 1, title: 'Eggs' }, { id: 2, title: 'Milk' }]).run

    def update_each_returning_row
      Todo.where(done: false).update_each([{ id: 1, title: 'Eggs' }]).returning(Id).run
    end

    def delete = Todo.where(done: true).delete.run

    def delete! = Todo.where(done: true).delete.run!

    def delete_returning_row = Todo.where(done: true).delete.returning(Id).run

    def delete_returning_table! = Todo.where(done: true).delete.returning.run!
  end

  module Reads
    def run = Todo.where(done: false).run

    def run_selecting_row = Todo.select(Id).where(done: false).run

    def first_selecting_row = Todo.where(done: false).select(Id).first

    def raw = Skyward.query('SELECT id FROM todos').run

    def raw_returning_row = Skyward.query(Id, 'SELECT id FROM todos WHERE done = ?', false).run
  end

  module Merges
    def merge = Todo.where(done: false).merge(Todo.order(:id))

    def merge_selecting_row = Todo.select(Id).merge(Todo.where(done: false))
  end

  module Expressions
    def column = Todo[:title]

    def condition = Todo[:id].gt(1).and(Todo[:title].eq(['Eggs', nil])).or(Todo[:done]).not

    def where = Todo.where(Todo[:id].lt(Skyward.fragment('abs(?)', Todo[:id])), done: false)

    def order = Todo.order(Todo[:title].desc, :id)

    def select = Todo.select(Id, id: Skyward.fragment('? + ?', Todo[:id], 1))
  end
end
