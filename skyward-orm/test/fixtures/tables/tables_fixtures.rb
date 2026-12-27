# frozen_string_literal: true

require 'date'

module TablesFixtures
  class List < Skyward::ORM::Record
    table :lists

    attr_reader :id, :name
  end

  class Todo < Skyward::ORM::Record
    table :todos
    references :list_id, List, on_delete: :cascade
    default priority: :normal, done: false, created_at: Skyward.sql('now()')
    check :title, length: 1..200
    index :list_id, :done

    attr_reader :id, :list_id, :title, :priority, :due_on, :done, :created_at

    def overdue?(today = Date.today) = !done && !due_on.nil? && due_on < today
  end

  class Webhook < Skyward::ORM::Record
    table :webhooks

    attr_reader :id, :settings, :payload
  end

  class Searched < Skyward::ORM::Record
    table :searches

    attr_reader :id, :title, :search
  end

  class Product < Skyward::ORM::Record
    table :products

    attr_reader :id, :price, :discount
  end

  class Arrayed < Skyward::ORM::Record
    table :arrays

    attr_reader :id, :integers, :floats, :decimals, :strings, :bools, :dates, :times, :weekdays, :tags
  end

  class Typed < Skyward::ORM::Record
    attr_reader :integer,
                :float,
                :string,
                :bool,
                :date,
                :time,
                :enum,
                :optional,
                :or_nil,
                :aliased,
                :nullable_enum,
                :decimal,
                :nullable_decimal,
                :json,
                :nullable_json,
                :untyped,
                :unannotated
  end

  class Sized < Skyward::ORM::Record
    attr_reader :size, :nullable_size, :only_size, :sizes
  end

  class Tuple < Skyward::ORM::Record
    attr_reader :tags
  end

  class Holder < Skyward::ORM::Record
    attr_reader :pair
  end

  class Nested < Skyward::ORM::Record
    attr_reader :node
  end

  class Listed < Skyward::ORM::Record
    attr_reader :tags
  end

  class Grid < Skyward::ORM::Record
    attr_reader :rows
  end

  class Loose < Skyward::ORM::Record
    attr_reader :items
  end

  class Documented < Skyward::ORM::Record
    attr_reader :documents
  end

  class Plotted < Skyward::ORM::Record
    attr_reader :coordinates
  end

  class Grouped < Skyward::ORM::Record
    attr_reader :lists
  end

  class Recorded < Skyward::ORM::Record
    attr_reader :point
  end

  class Classed < Skyward::ORM::Record
    attr_reader :list
  end

  class Hashed < Skyward::ORM::Record
    attr_reader :settings
  end

  class Mixed < Skyward::ORM::Record
    attr_reader :value
  end

  class SymbolsAndStrings < Skyward::ORM::Record
    attr_reader :size
  end

  class Literal < Skyward::ORM::Record
    attr_reader :kind
  end

  class Annotated < Skyward::ORM::Record
    attr_reader :tags #: Array[String]
  end

  class Misnamed < Skyward::ORM::Record
    attr_reader :memo #: Memo
  end

  class Misspelt < Skyward::ORM::Record
    primary_key :cdoe
    references :lsit_id, List
    default dnoe: false
    unique :emial
    check :titel, length: 1..200
    index :lsit_id, :due_on

    attr_reader :code, :list_id, :title, :done, :email
  end

  class Keyless < Skyward::ORM::Record
    attr_reader :ids
  end

  Pair = Class.new
  Node = Class.new
  Memo = Class.new

  class Refined < Skyward::ORM::Record
    attr_reader :id, :logins, :rank, :invited_by, :avatar
  end

  class Upload < Skyward::ORM::Record
    table :uploads

    attr_reader :id, :content, :thumbnail
  end

  class Identified < Skyward::ORM::Record
    attr_reader :ids
  end

  class Unsigned < Skyward::ORM::Record
    attr_reader :id
  end

  Overdue = Data.define(:title, :days_late)

  Due = Data.define(:title, :due_on, :note)

  TodoTitle = Data.define(:id, :title)
  TodoWithList = Data.define(:id, :title, :list_name)
  OpenCount = Data.define(:list_id, :open)

  Labelled = Data.define(:priority)
  Progress = Data.define(:list_id, :finished)
end
