# frozen_string_literal: true

require 'date'

module TablesFixtures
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
    field :created_at, :time, description: 'When it was created.', default: Skyward.sql('now()')

    index :list_id, :done

    def overdue?(today = Date.today) = !done && !due_on.nil? && due_on < today
  end

  class Webhook < Skyward::ORM::Record
    table :webhooks

    field :id, :integer, description: 'The id.'
    field :settings, :json, description: 'The settings.'
    field :payload, nullable(:json), description: 'The payload.'
  end

  class Searched < Skyward::ORM::Record
    table :searches

    field :id, :integer, description: 'The id.'
    field :title, :string, description: 'The title.'
    field :search, :string, description: 'The search.'
  end

  class Coded < Skyward::ORM::Record
    table :coded
    primary_key :code

    field :code, :uuid, description: 'The key.'
    field :name, :string, description: 'The name.'
  end

  class Product < Skyward::ORM::Record
    table :products

    field :id, :integer, description: 'The id.'
    field :price, :decimal, description: 'The price.'
    field :discount, nullable(:decimal), description: 'The discount.'
  end

  class Arrayed < Skyward::ORM::Record
    table :arrays

    field :id, :integer, description: 'The id.'
    field :integers, [:integer], description: 'The integers.'
    field :floats, [:float], description: 'The floats.'
    field :decimals, [:decimal], description: 'The decimals.'
    field :strings, [:string], description: 'The strings.'
    field :bools, [:boolean], description: 'The bools.'
    field :dates, [:date], description: 'The dates.'
    field :times, [:time], description: 'The times.'
    field :weekdays, [enum(:mon, :tue, :wed, :thu, :fri)], description: 'The weekdays.'
    field :tags, nullable([:string]), description: 'The tags.'
  end

  class Typed < Skyward::ORM::Record
    field :integer, :integer, description: 'The integer.'
    field :float, :float, description: 'The float.'
    field :string, :string, description: 'The string.'
    field :bool, :boolean, description: 'The bool.'
    field :date, :date, description: 'The date.'
    field :time, :time, description: 'The time.'
    field :enum, enum(:low, :high), description: 'The enum.'
    field :optional, nullable(:integer), description: 'The optional.'
    field :nullable_enum, nullable(enum(:low, :high)), description: 'The nullable enum.'
    field :decimal, :decimal, description: 'The decimal.'
    field :json, :json, description: 'The json.'
    field :untyped, :untyped, description: 'The untyped.'
  end

  class Sized < Skyward::ORM::Record
    field :size, enum('small', 'large'), description: 'The size.'
    field :nullable_size, nullable(enum('small', 'large')), description: 'The nullable size.'
    field :sizes, [enum('small', 'large')], description: 'The sizes.'
  end

  class Numbered < Skyward::ORM::Record
    field :payments, enum(12, 24), description: 'The payments a year.'
    field :nullable_payments, nullable(enum(12, 24)), description: 'The nullable payments a year.'
    field :payment_options, [enum(12, 24)], description: 'The payments a year to choose from.'
  end

  class Misspelt < Skyward::ORM::Record
    primary_key :cdoe

    field :code, :string, description: 'The code.'
    field :list_id, :integer, description: 'The list it belongs to.'
    field :title, :string, description: 'The title.'
    field :email, :string, description: 'The email.'

    unique :emial
    check :titel, Skyward.sql("title <> ''")
    index :lsit_id, :due_on
  end

  class Keyless < Skyward::ORM::Record
    field :name, :string, description: 'The name.'
  end

  class Upload < Skyward::ORM::Record
    table :uploads

    field :id, :integer, description: 'The id.'
    field :content, :bytes, description: 'The content.'
    field :thumbnail, nullable(:bytes), description: 'The thumbnail.'
  end

  Overdue = Skyward.data do
    field :title, :string, description: 'The title.'
    field :days_late, :integer, description: 'How many days late it is.'
  end

  Due = Skyward.data do
    field :title, :string, description: 'The title.'
    field :due_on, :date, description: 'The day it is due.'
    field :note, :untyped, description: 'The note.'
  end

  TodoTitle = Skyward.data { pick Todo, :id, :title }

  TodoId = Skyward.data { pick Todo, :id }

  TodoDue = Skyward.data { pick Todo, :due_on }

  TodoDone = Skyward.data { pick Todo, :done }

  TodoCount = Skyward.data do
    field :count, :integer, description: 'How many rows there are.'
  end

  ProductPrice = Skyward.data { pick Product, :price }

  ListId = Skyward.data { pick List, :id }

  ListName = Skyward.data { pick List, :name }

  ListPair = Skyward.data { pick List, :id, :name }

  TodoWithList = Skyward.data do
    pick Todo, :id, :title
    field :list_name, :untyped, description: "The list's name."
  end

  OpenCount = Skyward.data do
    pick Todo, :list_id
    field :open, :untyped, description: 'How many are open.'
  end

  Labelled = Skyward.data { field :priority, :string, description: 'The priority.' }

  Progress = Skyward.data do
    field :list_id, :untyped, description: 'The list it belongs to.'
    field :finished, :boolean, description: 'Whether every todo is done.'
  end
end
