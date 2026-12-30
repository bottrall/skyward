# frozen_string_literal: true

require 'date'

module MigrationsFixtures
  class List < Skyward::ORM::Record
    table :lists

    field :id, :integer, description: 'The id.'
    field :name, :string, description: 'The name.'
  end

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

  class NotedTodo < Skyward::ORM::Record
    table :todos

    field :id, :integer, description: 'The id.'
    field :list_id, :integer, description: 'The list it belongs to.'
    field :title, :string, description: 'The title.'
    field :priority, enum(:low, :normal, :high), description: 'The priority.'
    field :due_on, nullable(:date), description: 'The day it is due.'
    field :done, :boolean, description: 'Whether it is done.'
    field :created_at, :time, description: 'When it was created.'
    field :notes, nullable(:string), description: 'The notes.'
    field :rank, :integer, description: 'The rank.', default: 0
    field :code, :string, description: 'The code.'
    field :extra, :untyped, description: 'The extra.'
  end

  class Attachment < Skyward::ORM::Record
    table :attachments

    field :id, :integer, description: 'The id.'
    field :todo_id, :integer, description: 'The todo it belongs to.', references: Todo
  end

  class Member < Skyward::ORM::Record
    table :members
    primary_key :email

    field :email, :string, description: 'The email.'
    field :list_id, nullable(:integer), description: 'The list it belongs to.', references: List, on_delete: :set_null
    field :mentor_email, nullable(:string), description: "The mentor's email.", references: Member
    field :handle, :string, description: 'The handle.', length: (3..)
    field :nickname, :string, description: 'The nickname.', default: "it's me", length: ..20
    field :score, :float, description: 'The score.', default: 1.5
    field :joined_on, :date, description: 'The day they joined.', default: Date.new(2026, 10, 18)
    field :role, nullable(enum(:admin, :member)), description: 'The role.'
    field :note, nullable(:string), description: 'The note.'

    unique :handle
    unique :list_id, :handle
    check :handle, Skyward.sql('handle = lower(handle)')
  end

  class Grant < Skyward::ORM::Record
    table :grant

    field :id, :integer, description: 'The id.'
    field :group, nullable(:integer), description: 'The grant it is grouped under.', references: Grant
    field :order, :string, description: 'The order.', length: 1..100
    field :check, enum(:select, :insert), description: 'What it allows.'
    field :limit, nullable(:integer), description: 'The limit.', range: 1..9

    unique :order
    index :check
  end

  class Regrant < Skyward::ORM::Record
    table :grant

    field :id, :integer, description: 'The id.'
    field(
      :group,
      nullable(:integer),
      description: 'The grant it is grouped under.',
      references: Regrant,
      on_delete: :cascade
    )
    field :to, :string, description: 'Who it goes to.', length: 1..50
    field :check, enum(:select, :insert), description: 'What it allows.'
    field :limit, :string, description: 'The limit.'
    field :when, :integer, description: 'When it starts.', default: 0

    index :check, :to
  end

  class Scrap < Skyward::ORM::Record
    table :scraps

    field :id, :integer, description: 'The id.'
    field :payload, :untyped, description: 'The payload.'
  end

  class Counter < Skyward::ORM::Record
    table :counters

    field :id, :int32, description: 'The id.'
    field :hits, :int16, description: 'The hits.'
  end

  class Tally < Skyward::ORM::Record
    table :tallies

    field :id, :int16, description: 'The id.'
  end

  class Visit < Skyward::ORM::Record
    table :visits

    field :id, :uuid, description: 'The id.', default: Skyward.sql('gen_random_uuid()')
    field :invited_by, nullable(:uuid), description: 'Who invited them.'
  end

  class Upload < Skyward::ORM::Record
    table :uploads

    field :id, :integer, description: 'The id.'
    field :content, :bytes, description: 'The content.', default: "it's \\ \xFF\x00"
    field :thumbnail, :bytes, description: 'The thumbnail.', default: ''
    field :digest, nullable(:bytes), description: 'The digest.'
  end

  class Webhook < Skyward::ORM::Record
    table :webhooks

    field :id, :integer, description: 'The id.'
    field(
      :settings,
      :json,
      description: 'The settings.',
      default: { 'retries' => 3, "it's" => [1.5, nil, { 'on' => true }], 'ü' => '' }
    )
    field :payload, nullable(:json), description: 'The payload.'
  end

  class Product < Skyward::ORM::Record
    table :products

    field :id, :integer, description: 'The id.'
    field :price, :decimal, description: 'The price.', default: BigDecimal('1.5')
    field :fee, :decimal, description: 'The fee.', default: -2
    field :discount, nullable(:decimal), description: 'The discount.'
  end

  class Shelf < Skyward::ORM::Record
    table :shelves

    field :id, :integer, description: 'The id.'
    field :integers, [:integer], description: 'The integers.', default: []
    field :floats, [:float], description: 'The floats.', default: [1e20, -1.5]
    field :decimals, [:decimal], description: 'The decimals.', default: [2, BigDecimal('0.5')]
    field :strings, [:string], description: 'The strings.', default: ["it's", 'a,b', 'say "hi"', 'NULL', '']
    field :bools, [:boolean], description: 'The bools.', default: [true, false]
    field :dates, [:date], description: 'The dates.', default: [Date.new(2026, 10, 18)]
    field :times, [:time], description: 'The times.', default: [Time.utc(2026, 10, 18, 9, 30, 1/2r)]
    field :weekdays, [enum(:mon, :tue, :wed, :thu, :fri)], description: 'The weekdays.', default: %i[mon]
    field :tags, nullable([:string]), description: 'The tags.'
  end

  class Crate < Skyward::ORM::Record
    table :crates

    field :id, :integer, description: 'The id.'
    field :tags, :untyped, description: 'The tags.', default: Skyward.sql("'{}'::text[]")
    field :labels, [:string], description: 'The labels.', default: Skyward.sql("'{}'::text[]")
    field :kind, :string, description: 'The kind.', default: Skyward.sql("'normal'::text")
  end

  def self.create_todos(adapter)
    created = [List, Todo].map do |klass|
      Skyward::ORM::Migrations::CreateTable.new(klass:, columns: klass.schema.columns.values)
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
