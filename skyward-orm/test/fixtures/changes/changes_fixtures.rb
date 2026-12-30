# frozen_string_literal: true

module ChangesFixtures
  WORDS = Object.new.extend(Skyward::Core::Types::Words)

  class Owner < Skyward::ORM::Record
    table :owners

    field :id, :integer, description: 'The id.'
    field :name, :string, description: 'The name.'
  end

  class CheckedOwner < Skyward::ORM::Record
    table :owners

    field :id, :integer, description: 'The id.'
    field :name, :string, description: 'The name.', length: (1..)
  end

  NOTE = { name: :note, type: WORDS.nullable(:string) }.freeze

  def self.item(
    on_delete: :cascade,
    statuses: %i[open closed],
    status: :open,
    title: 1..100,
    rank: :integer,
    note: {},
    code: [:code],
    index: [:owner_id],
    &extra
  )
    name, type, options = { **NOTE, **note }.then { |given| [given[:name], given[:type], given.except(:name, :type)] }
    Class.new(Skyward::ORM::Record) do
      table :items

      field :id, :integer, description: 'The id.'
      field(:owner_id, :integer, description: 'Who owns it.', references: Owner, on_delete:)
      field :title, :string, description: 'The title.', length: title
      field :code, :string, description: 'The code.'
      field :status, enum(*statuses), description: 'The status.', default: status
      field name, type, description: 'A note.', **options if name
      field :rank, nullable(rank), description: 'The rank.'

      unique(*code)
      index(*index)
      class_eval(&extra) if extra
    end
  end

  def self.weighed(rank)
    item(title: nil, rank:) do
      check :rank, Skyward.sql('rank >= 0')
      check :title, Skyward.sql('length(title) > rank')
    end
  end

  Item = item
  Dropped = item(note: { name: nil })
  Renamed = item(note: { name: :remark })
  Added = item { field :pinned, nullable(:string), description: 'Who pinned it.' }
  Serialed = item do
    field :serial, nullable(:string), description: 'The serial number.'
    unique :serial
  end
  Stamped = item do
    field :added_at, :time, description: 'When it was added.', default: Skyward.sql('CURRENT_TIMESTAMP')
  end
  Levelled = item { field :level, enum(-1, 12, 24), description: 'The level.', default: -1 }
  Retyped = item(rank: :string)
  Noted = item(note: { default: 'a\\b é' })
  Encoded = item(note: { type: WORDS.nullable(:bytes), default: 'a\\b é' })
  EncodedWithoutDefault = item(note: { type: WORDS.nullable(:bytes) })
  Required = item(note: { type: :string })
  Redefaulted = item(status: :closed)
  Unchecked = item(title: nil)
  Tightened = item(title: 1..50)
  Compared = item(title: nil) { check :title, Skyward.sql('title <> code') }
  Extended = item(statuses: %i[open closed held])
  Weighed = weighed(:float)
  Reweighed = weighed(:decimal)
  Checked = item(note: { length: ..500 })
  Paired = item(code: %i[owner_id code])
  Reindexed = item(index: %i[owner_id status])
  Restricted = item(on_delete: :restrict)
end
