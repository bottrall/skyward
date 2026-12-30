# frozen_string_literal: true

require 'test_helper'

module TypesFixtures
  Todo = Skyward.data do
    field :title, :string, description: 'What needs doing.'
  end

  Empty = Class.new.extend(Skyward::Core::Types::Shape)
end

describe Skyward::Core::Types do
  words = Object.new.extend(Skyward::Core::Types::Words)
  types = Skyward::Core::Types
  todo = TypesFixtures::Todo

  describe '.read' do
    it "refuses a value that can't be a type" do
      assert_raises_with_message(
        ArgumentError,
        "\"string\" isn't a type. Use a type such as :string, or a Skyward.data class"
      ) { types.read('string') }
    end

    it "refuses a Symbol that isn't a type, suggesting the closest" do
      assert_raises_with_message(ArgumentError, ":strng isn't a type. Did you mean :string?") { types.read(:strng) }
    end

    it 'refuses a Symbol close to no type, suggesting none' do
      assert_raises_with_message(ArgumentError, ":colour isn't a type.") { types.read(:colour) }
    end

    it 'refuses a list that names no type, or more than one' do
      { [] => '[]', %i[string integer] => '[:string, :integer]' }.each do |list, written|
        assert_raises_with_message(
          ArgumentError, "#{written} isn't a type. A list names the one type of its items, such as [:string]"
        ) { types.read(list) }
      end
    end

    it 'refuses a class with no fields' do
      assert_raises_with_message(ArgumentError, "String isn't a type. Define its fields with Skyward.data") do
        types.read(String)
      end
    end

    it 'refuses a class with no name, or some of its fields' do
      unnamed = Skyward.data { field :title, :string, description: 'What needs doing.' }
      reason = "a class with no name can't be a type. Assign it to a constant, such as Todo = Skyward.data { ... }"

      [unnamed, unnamed.partial].each do |type|
        assert_raises_with_message(ArgumentError, reason) { types.read(type) }
      end
    end

    it 'refuses a class with no fields of its own' do
      assert_raises_with_message(
        ArgumentError,
        "TypesFixtures::Empty can't be a type, because it has no fields of its own"
      ) { types.read(TypesFixtures::Empty) }
    end

    it 'reads a Symbol, a list and a class' do
      assert_equal(
        [
          types::Scalar.new(name: :string),
          types::ArrayOf.new(type: types::Scalar.new(name: :integer)),
          types::Named.new(klass: todo)
        ],
        [types.read(:string), types.read([:integer]), types.read(todo)]
      )
    end

    it 'returns a type it already read' do
      read = [:string, [:string], todo].map { |spec| types.read(spec) }
      read += [words.enum(:low), words.nullable(:string), words.any_of(:string, :integer), todo.partial]

      assert_equal(read, read.map { |type| types.read(type) })
    end
  end

  describe '.union' do
    it 'is the type itself when there is only one, however often' do
      assert_equal types.read(:string), types.union([types.read(:string), types.read(:string)])
    end

    it 'has the members of the unions in it' do
      inner = types.union([types.read(:string), types.read(:integer)])

      assert_equal types::Union.new(types: %i[string integer float].map { |name| types.read(name) }),
                   types.union([inner, types.read(:float)])
    end

    it 'is nullable when a member is' do
      assert_equal words.nullable(words.any_of(:string, :integer)),
                   types.union([words.nullable(:string), types.read(:integer)])
    end
  end

  describe '.present' do
    it 'is the type inside a nullable one' do
      assert_equal types.read(:string), types.present(words.nullable(:string))
    end

    it 'is any other type itself' do
      assert_equal types.read(:string), types.present(types.read(:string))
    end
  end

  describe '.required?' do
    it 'is false with a default' do
      refute types.required?(types.read(:string), '')
    end

    it 'is false for a type that may be null' do
      refute types.required?(words.nullable(:string), nil)
    end

    it 'is true otherwise' do
      assert types.required?(types.read(:string), nil)
    end
  end

  describe '.written' do
    it 'writes each type as RBS' do
      specs = {
        'Hash[String, untyped]' => :json,
        'bool' => :boolean,
        ':low | "two"' => types::Enum.new(values: [:low, 'two']),
        '(:low | :high)?' => words.nullable(words.enum(:low, :high)),
        '(:low)?' => words.nullable(words.enum(:low)),
        '-1 | 12' => words.enum(-1, 12),
        '(Integer | String)?' => words.nullable(words.any_of(:integer, :string)),
        'Array[Integer?]' => [words.nullable(:integer)],
        'TypesFixtures::Todo' => todo,
        'TypesFixtures::Todo::partial' => todo.partial,
        'String | Integer' => words.any_of(:string, :integer)
      }

      assert_equal(specs.keys, specs.values.map { |spec| types.written(types.read(spec)) })
    end

    it 'is RBS for a nullable enum of one value' do
      written = types.written(words.nullable(words.enum(:low)))

      assert_instance_of RBS::Types::Optional, RBS::Parser.parse_type(written)
    end

    it 'puts the root before each class' do
      specs = {
        '::Hash[::String, untyped]' => :json,
        'bool' => :boolean,
        '::Array[::TypesFixtures::Todo]?' => words.nullable([todo]),
        '::TypesFixtures::Todo::partial | ::Date' => words.any_of(todo.partial, :date)
      }

      assert_equal(specs.keys, specs.values.map { |spec| types.written(types.read(spec), root: '::') })
    end
  end

  describe '.fits?' do
    def fits?(spec, value) = Skyward::Core::Types.fits?(Skyward::Core::Types.read(spec), value)

    it 'takes only a value of the class a scalar is' do
      values = {
        string: 'a',
        integer: 1,
        float: 1.5,
        decimal: BigDecimal('1.5'),
        boolean: false,
        date: Date.new(2026, 1, 1),
        time: Time.at(0),
        uuid: '0199d1c5-9f0b-7a1e-8c57-0a1b2c3d4e5f',
        bytes: 'a',
        int32: 1,
        int16: 1,
        json: {}
      }

      assert_equal([[true, false]], values.map { |name, value| [fits?(name, value), fits?(name, :other)] }.uniq)
    end

    it "doesn't take a String that isn't a UUID as one, even with bytes that aren't UTF-8" do
      assert_equal([false, false], ['a', "\xE9"].map { |value| fits?(:uuid, value) })
    end

    it 'takes only the integers an int32 and an int16 hold' do
      largest = { int32: 2_147_483_647, int16: 32_767 }

      assert_equal(
        [[true, false, true, false]],
        largest.map { |name, max| [max, max + 1, -max - 1, -max - 2].map { |value| fits?(name, value) } }.uniq
      )
    end

    it "doesn't take a DateTime as a date" do
      refute fits?(:date, DateTime.new(2026, 1, 1))
    end

    it 'takes anything as untyped' do
      assert fits?(:untyped, :anything)
    end

    it 'takes only a value an enum lists' do
      assert_equal([true, false], [:low, 'low'].map { |value| fits?(words.enum(:low), value) })
    end

    it "doesn't take a Float equal to an Integer an enum lists" do
      assert_equal([true, false], [12, 12.0].map { |value| fits?(words.enum(12, 24), value) })
    end

    it 'takes nil, or what fits inside, as nullable' do
      assert_equal([true, true, false], [nil, 1, '1'].map { |value| fits?(words.nullable(:integer), value) })
    end

    it 'takes an Array whose every item fits as a list' do
      assert_equal([true, false, false], [[1], [1, '2'], 1].map { |value| fits?([:integer], value) })
    end

    it 'takes only an instance as a class, and a Hash as a partial one' do
      values = [todo.new(title: 'Buy milk'), { title: 'Buy milk' }]

      assert_equal(
        [[true, false], [false, true]],
        [todo, todo.partial].map { |spec| values.map { |value| fits?(spec, value) } }
      )
    end

    it 'takes what fits a member of a union' do
      assert_equal([true, false], [1, 1.5].map { |value| fits?(words.any_of(:string, :integer), value) })
    end
  end
end
