# frozen_string_literal: true

require 'date'

module MigrationsFixtures
  class List < Skyward::ORM::Record
    table :lists

    attr_reader :id, :name
  end

  class Todo < Skyward::ORM::Record
    table :todos
    references :list_id, List, on_delete: :cascade
    default priority: :normal, done: false, created_at: Skyward.sql('CURRENT_TIMESTAMP')
    check :title, length: 1..200
    index :list_id, :done

    attr_reader :id, :list_id, :title, :priority, :due_on, :done, :created_at
  end

  class NotedTodo < Skyward::ORM::Record
    table :todos
    default rank: 0

    attr_reader :id, :list_id, :title, :priority, :due_on, :done, :created_at, :notes, :rank, :code, :extra
  end

  class Attachment < Skyward::ORM::Record
    table :attachments
    references :todo_id, Todo

    attr_reader :id, :todo_id
  end

  class Member < Skyward::ORM::Record
    table :members
    primary_key :email
    references :list_id, List, on_delete: :set_null
    references :mentor_email, Member
    default nickname: "it's me", score: 1.5, joined_on: Date.new(2026, 10, 18), note: nil
    unique :handle
    unique :list_id, :handle
    check :handle, length: (3..)
    check :handle, Skyward.sql('handle = lower(handle)')
    check :nickname, length: ..20

    attr_reader :email, :list_id, :mentor_email, :handle, :nickname, :score, :joined_on, :role, :note
  end

  class Grant < Skyward::ORM::Record
    table :grant
    references :group, Grant
    unique :order
    check :order, length: 1..100
    index :check

    attr_reader :id, :group, :order, :check, :limit
  end

  class Regrant < Skyward::ORM::Record
    table :grant
    references :group, Regrant, on_delete: :cascade
    default when: 0
    check :to, length: 1..50
    index :check, :to

    attr_reader :id, :group, :to, :check, :limit, :when
  end

  class Scrap < Skyward::ORM::Record
    table :scraps

    attr_reader :id, :payload
  end

  class Counter < Skyward::ORM::Record
    table :counters

    attr_reader :id, :hits
  end

  class Tally < Skyward::ORM::Record
    table :tallies

    attr_reader :id
  end

  class Visit < Skyward::ORM::Record
    table :visits
    default id: Skyward.sql('gen_random_uuid()')

    attr_reader :id, :invited_by
  end

  class Upload < Skyward::ORM::Record
    table :uploads
    default content: "it's \\ \xFF\x00", thumbnail: ''

    attr_reader :id, :content, :thumbnail, :digest
  end

  class Webhook < Skyward::ORM::Record
    table :webhooks
    default settings: { 'retries' => 3, "it's" => [1.5, nil, { 'on' => true }], 'ü' => '' }

    attr_reader :id, :settings, :payload
  end

  class Product < Skyward::ORM::Record
    table :products
    default price: BigDecimal('1.5'), fee: -2

    attr_reader :id, :price, :fee, :discount
  end

  class Shelf < Skyward::ORM::Record
    table :shelves
    default integers: [],
            floats: [1e20, -1.5],
            decimals: [2, BigDecimal('0.5')],
            strings: ["it's", 'a,b', 'say "hi"', 'NULL', ''],
            bools: [true, false],
            dates: [Date.new(2026, 10, 18)],
            times: [Time.utc(2026, 10, 18, 9, 30, 1/2r)],
            weekdays: %i[mon]

    attr_reader :id, :integers, :floats, :decimals, :strings, :bools, :dates, :times, :weekdays, :tags
  end

  class Crate < Skyward::ORM::Record
    table :crates
    default tags: Skyward.sql("'{}'::text[]"), labels: Skyward.sql("'{}'::text[]"), kind: Skyward.sql("'normal'::text")

    attr_reader :id, :tags, :labels, :kind
  end

  def self.create_todos(adapter)
    builder = Skyward::Core::Signatures.load(File.expand_path('sig', __dir__))
    types = Skyward::ORM::Tables::ColumnTypes.new(Skyward::Core::Types::Reader.new(builder))
    created = [List, Todo].map do |klass|
      Skyward::ORM::Migrations::CreateTable.new(klass:, columns: types.columns(klass))
    end
    Skyward::ORM::Migrations::Script.write(created, adapter).split("-- down\n").fetch(0)
  end

  def self.rework_todos
    [
      Skyward::ORM::Migrations::RenameColumn.new(from: :notes, to: :details),
      Skyward::ORM::Migrations::ChangeNullable.new(column: :due_on, nullable: false),
      Skyward::ORM::Migrations::AddIndex.new(
        index: Skyward::ORM::Catalog::Index.new(
          name: 'todos_due_on_index',
          columns: [:due_on],
          unique: false,
          definition: 'CREATE INDEX "todos_due_on_index" ON "todos" ("due_on")'
        )
      )
    ]
  end
end
