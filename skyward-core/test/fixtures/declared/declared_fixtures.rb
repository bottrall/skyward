# frozen_string_literal: true

module DeclaredFixtures
  class Shop
    def items = []

    Item = Skyward.data do
      field :id, :integer, description: 'The ID.'
      field :kind, enum(:fruit, :tool), description: 'What it is.', default: :fruit
      field :labels, [enum('on sale', 'new')], description: "What it's marked."
      field :end, nullable(enum(:left, :right)), description: 'Which end it is at.'
    end
  end

  module Order
    Fill = Skyward.data do
      field :partial, enum(:yes, :no), description: 'Whether only some of it is filled.'
    end
  end

  Team = Skyward.data do
    field :members, [:string], description: "Who's in it."
    field :with, :string, description: 'Who it works with.'
    field :to_h, :string, description: "What it's called for short."
  end

  class Table
    extend Skyward::Core::Types::Shape

    def rows = []
  end

  Gone = Skyward.data { field :id, :integer, description: 'The ID.' }
  Kept = Gone #: singleton(Data)
  send(:remove_const, :Gone)

  Replaced = Skyward.data { field :id, :integer, description: 'The ID.' }
  Before = Replaced #: singleton(Data)
  send(:remove_const, :Replaced)
  const_set(:Replaced, :another)
end
