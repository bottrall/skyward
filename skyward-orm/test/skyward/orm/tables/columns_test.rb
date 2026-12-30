# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/tables/tables_fixtures'

module ColumnsFixtures
  Undescribed = Data.define(:title)
end

describe Skyward::ORM::Tables::Columns do
  columns = Skyward::ORM::Tables::Columns

  def column(name, type, nullable: false, union: [], element: nil)
    Skyward::ORM::Tables::Column.new(name:, type:, nullable:, union:, element:)
  end

  describe '.names' do
    it "refuses a class that isn't a table class or a Skyward.data class" do
      assert_raises_with_message(
        ArgumentError, "ColumnsFixtures::Undescribed isn't a row class. Use a table class or a Skyward.data class"
      ) { columns.names(ColumnsFixtures::Undescribed) }
    end

    it "is a Skyward.data class's fields, in order" do
      assert_equal %i[id title], columns.names(TablesFixtures::TodoTitle)
    end
  end

  describe '.of' do
    it "refuses a class that isn't a row class" do
      assert_raises_with_message(
        ArgumentError, "String isn't a row class. Use a table class or a Skyward.data class"
      ) { columns.of(String) }
    end

    it "is each of a row class's fields as a column" do
      assert_equal [column(:title, :string), column(:due_on, :date), column(:note, :untyped)],
                   columns.of(TablesFixtures::Due)
    end

    it 'names the class of a field no column can hold' do
      row = Skyward.data { field :list, TablesFixtures::List, description: 'The list.' }

      assert_raises_with_message(
        ArgumentError,
        "#{row}: list is TablesFixtures::List, which isn't a column type. #{columns::COLUMN_TYPES}"
      ) { columns.of(row) }
    end
  end

  describe '.read' do
    words = Object.new.extend(Skyward::Core::Types::Words)

    {
      'a class' => [TablesFixtures::List, 'TablesFixtures::List'],
      'a mix of types' => [words.any_of(:string, :integer), 'String | Integer'],
      'a list of a nullable type' => [[words.nullable(:string)], 'Array[String?]'],
      'a list of lists' => [[[:integer]], 'Array[Array[Integer]]'],
      'a list of a type SQL has no array of' => [[:json], 'Array[Hash[String, untyped]]'],
      'a list of a class' => [[TablesFixtures::List], 'Array[TablesFixtures::List]']
    }.each do |refused, (type, written)|
      it "refuses #{refused}" do
        assert_raises_with_message(
          ArgumentError, "value is #{written}, which isn't a column type. #{columns::COLUMN_TYPES}"
        ) { columns.read(Skyward::Core::Types::Fields.build(:value, type, description: 'A value.')) }
      end
    end

    it 'reads each type, nullable or not' do
      expected = [
        column(:integer, :integer),
        column(:float, :float),
        column(:string, :string),
        column(:bool, :boolean),
        column(:date, :date),
        column(:time, :time),
        column(:enum, :enum, union: %i[low high]),
        column(:optional, :integer, nullable: true),
        column(:nullable_enum, :enum, nullable: true, union: %i[low high]),
        column(:decimal, :decimal),
        column(:json, :json),
        column(:untyped, :untyped)
      ]

      assert_equal(expected, TablesFixtures::Typed.fields.map { |field| columns.read(field) })
    end

    it 'reads an enum of strings, nullable and in a list, keeping its strings' do
      expected = [
        column(:size, :string_enum, union: %w[small large]),
        column(:nullable_size, :string_enum, nullable: true, union: %w[small large]),
        column(:sizes, :array, element: :string_enum, union: %w[small large])
      ]

      assert_equal(expected, TablesFixtures::Sized.fields.map { |field| columns.read(field) })
    end

    it 'reads an enum of Integers, nullable and in a list, keeping its Integers' do
      expected = [
        column(:payments, :integer_enum, union: [12, 24]),
        column(:nullable_payments, :integer_enum, nullable: true, union: [12, 24]),
        column(:payment_options, :array, element: :integer_enum, union: [12, 24])
      ]

      assert_equal(expected, TablesFixtures::Numbered.fields.map { |field| columns.read(field) })
    end

    it "reads a list of each element type, keeping an enum's symbols, and a nullable one" do
      expected = [
        column(:id, :integer),
        column(:integers, :array, element: :integer),
        column(:floats, :array, element: :float),
        column(:decimals, :array, element: :decimal),
        column(:strings, :array, element: :string),
        column(:bools, :array, element: :boolean),
        column(:dates, :array, element: :date),
        column(:times, :array, element: :time),
        column(:weekdays, :array, element: :enum, union: %i[mon tue wed thu fri]),
        column(:tags, :array, nullable: true, element: :string)
      ]

      assert_equal(expected, TablesFixtures::Arrayed.fields.map { |field| columns.read(field) })
    end
  end

  describe '.optional?' do
    it 'is true for the primary key, and a column that is nullable, untyped or has a default' do
      schema = Skyward::ORM::Tables::Declarations::EMPTY.with(defaults: { done: false })
      given = [
        column(:id, :integer),
        column(:due_on, :date, nullable: true),
        column(:note, :untyped),
        column(:done, :boolean),
        column(:title, :string)
      ]

      assert_equal([true, true, true, true, false], given.map { |column| columns.optional?(schema, column) })
    end
  end
end
