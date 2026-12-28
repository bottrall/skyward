# frozen_string_literal: true

require 'test_helper'

module DecodersFixtures
  Todo = Data.define(:id, :title)
  Titled = Data.define(:title)
  Reserved = Data.define(:end)

  class Keyworded
    attr_reader :id, :title

    def initialize(id:, title:)
      @id = id
      @title = title
      freeze
    end
  end
end

describe Skyward::ORM::Database::Decoders do
  decoders = Skyward::ORM::Database::Decoders
  todo = DecodersFixtures::Todo

  tagging = Module.new do
    extend self

    def decoding(column, value) = "[#{column.type.inspect}, #{value}]"
  end

  define_method(:column) do |name, type|
    Skyward::ORM::Tables::Column.new(name:, type:, nullable: true, union: [], element: nil)
  end

  define_method(:decode) do |row, values, positions: [0, 1]|
    decoders.compile(row, [column(:id, :integer), column(:title, :string)], positions, tagging).call(values)
  end

  describe '.compile' do
    it 'decodes each value by its column' do
      assert_equal todo.new(id: [:integer, 1], title: [:string, 'Milk']), decode(todo, [1, 'Milk'])
    end

    it "reads each value at its member's position" do
      assert_equal todo.new(id: [:integer, 1], title: [:string, 'Milk']), decode(todo, ['Milk', 1], positions: [1, 0])
    end

    it 'keeps nil as nil, without decoding it' do
      assert_equal todo.new(id: nil, title: nil), decode(todo, [nil, nil])
    end

    it "freezes the String literals a decoding writes, so they aren't allocated again for every row" do
      literal = Module.new do
        extend self

        def decoding(_column, _value) = "'decoded'"
      end
      titled = DecodersFixtures::Titled

      assert_predicate decoders.compile(titled, [column(:title, :string)], [0], literal).call(['Milk']).title, :frozen?
    end

    it "loads a table class's row, without new" do
      table = Class.new(Skyward::ORM::Record) do
        field :id, :untyped, description: 'The id.'
        field :title, :untyped, description: 'The title.'

        def self.new(**) = raise(NotImplementedError, "a decoder loads a table class's row")
      end

      assert_equal({ id: [:integer, 1], title: [:string, 'Milk'] }, decode(table, [1, 'Milk']).to_h)
    end

    it 'builds a table class that defines its own initialize with new, so its initialize runs' do
      table = Class.new(Skyward::ORM::Record) do
        field :id, :untyped, description: 'The id.'
        field :title, :untyped, description: 'The title.'

        def initialize(**columns)
          super(**columns, title: 'Initialized')
        end
      end

      assert_equal 'Initialized', decode(table, [1, 'Milk']).title
    end

    it "builds a class by its members' keywords" do
      keyworded = decode(DecodersFixtures::Keyworded, [1, 'Milk'])

      assert_equal [[:integer, 1], [:string, 'Milk']], [keyworded.id, keyworded.title]
    end

    it 'names a member called after a Ruby keyword' do
      reserved = DecodersFixtures::Reserved

      assert_equal reserved.new(end: [:integer, 2]),
                   decoders.compile(reserved, [column(:end, :integer)], [0], tagging).call([2])
    end
  end
end
