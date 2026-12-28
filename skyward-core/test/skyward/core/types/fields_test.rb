# frozen_string_literal: true

require 'test_helper'

module FieldsFixtures
  Todo = Skyward.data do
    field :title, :string, description: 'What needs doing.'
    field :done, :boolean, description: "Whether it's done."
  end
end

describe Skyward::Core::Types::Fields do
  words = Object.new.extend(Skyward::Core::Types::Words)
  fields = Skyward::Core::Types::Fields
  types = Skyward::Core::Types

  def build(type = :string, name: :title, description: 'A field.', **)
    Skyward::Core::Types::Fields.build(name, type, description:, **)
  end

  def refusal(...) = assert_raises(ArgumentError) { build(...) }.message

  describe '.build' do
    it "refuses a name that isn't a Symbol a keyword can have" do
      messages = ['title', :Title, :'due-on'].map { |name| refusal(name:) }

      assert_equal ["a field's name must be a Symbol, such as :title"], messages.uniq
    end

    it "refuses a description that isn't a String, or is blank" do
      assert_equal(
        ['description: must say what the field is, not nil', 'description: must say what the field is, not " "'],
        [nil, ' '].map { |description| refusal(description:) }
      )
    end

    it "refuses length: for a type that has none, even though it's nullable" do
      assert_equal ['length: is only for a :string, :bytes or list field'],
                   [:integer, words.nullable(:integer), words.enum('a')].map { |type|
                     refusal(type, length: 1..2)
                   }.uniq
    end

    it "refuses range: for a type that isn't a number" do
      assert_equal ['range: is only for a number'], [:string, [:integer]].map { |type| refusal(type, range: 1..2) }.uniq
    end

    it "refuses limits that aren't a Range of Integers with an end" do
      given = [5, 1.5..2, nil..nil, 'a'..'b']

      assert_equal(
        given.map { |range| "length: must be a Range of Integers, such as 1..200, not #{range.inspect}" },
        given.map { |range| refusal(length: range) }
      )
    end

    it 'refuses limits that nothing fits' do
      assert_equal ['length: 3..1 is empty', 'range: 1...1 is empty'],
                   [refusal(length: 3..1), refusal(:integer, range: 1...1)]
    end

    it 'refuses a range that leaves out its end for a number with a fraction, which could fall just before it' do
      message = 'range: must include its end for a :float or a :decimal, such as 0..1, not '

      assert_equal(
        ["#{message}0...1", "#{message}#{(...5).inspect}", "#{message}0...1"],
        [refusal(:float, range: 0...1), refusal(:decimal, range: ...5), refusal(words.nullable(:float), range: 0...1)]
      )
    end

    it "refuses a default or an example that doesn't fit the type" do
      assert_equal(
        [
          'default: must be Integer?, not "1"',
          'default: must be String, not ["a"]',
          'example: must be Array[String], not [1]',
          'default: must be Integer (-32768 to 32767), not 32768',
          'example: must be String (a UUID), not "1"'
        ],
        [
          refusal(words.nullable(:integer), default: '1'),
          refusal(default: ['a']),
          refusal([:string], example: [1]),
          refusal(:int16, default: 32_768),
          refusal(:uuid, example: '1')
        ]
      )
    end

    it 'refuses a default or an example outside its own limits' do
      message = 'its default: and example: must fit its own limits: '

      assert_equal(
        ["#{message}expected a length of 1 to 3, got 0", "#{message}expected at most 5, got 6"],
        [refusal(length: 1..3, default: ''), refusal(:integer, range: ..5, example: 6)]
      )
    end

    it 'reads the type, and keeps the rest' do
      field = build([:string], length: 1..3, default: ['a'], example: ['b'])

      assert_equal(
        types::Field.new(
          name: :title,
          type: types.read([:string]),
          description: 'A field.',
          default: ['a'],
          length: 1..3,
          range: nil,
          example: ['b']
        ),
        field
      )
    end

    it 'ends a range that leaves out its end on the Integer before' do
      assert_equal 1..4, build(:integer, range: 1...5).range
    end

    it 'takes a float range with no end, however it is written' do
      assert_equal 1..., build(:float, range: 1...).range
    end

    it 'takes an Integer as the default of a float or a decimal, in a list too' do
      defaults = [build(:float, default: 1), build(:decimal, default: 1), build([:float], default: [1])].map(&:default)

      assert_equal [1.0, BigDecimal(1), [1.0]].map(&:inspect), defaults.map(&:inspect)
    end

    it "keeps a frozen copy of the default, which every instance shares, and leaves the one it's given alone" do
      given = [+'a']
      kept = build([:string], default: given).default

      assert_equal [true, true, false], [kept.frozen?, kept.first.frozen?, given.frozen?]
    end
  end

  describe '.joined' do
    def join_refusal(added) = assert_raises(ArgumentError) { Skyward::Core::Types::Fields.joined([], added) }.message

    it 'refuses a field with the name of another, however often' do
      assert_equal ['it already has a field title. Define each field once'],
                   [2, 3].map { |times| join_refusal([build] * times) }.uniq
    end

    it 'is every field, in a frozen array' do
      title = build
      done = build(name: :done)
      joined = fields.joined([title], [done])

      assert_equal [[title, done], true], [joined, joined.frozen?]
    end
  end

  describe '.picked' do
    def pick_refusal(...) = assert_raises(ArgumentError) { Skyward::Core::Types::Fields.picked(...) }.message

    it 'refuses a source with no fields to pick' do
      assert_raises_with_message(ArgumentError, 'it takes a table class or a Skyward.data class, not String') do
        fields.picked(String, [:title])
      end
    end

    it 'refuses to pick nothing' do
      assert_raises_with_message(ArgumentError, 'name the fields to pick, such as :title') do
        fields.picked(FieldsFixtures::Todo, [])
      end
    end

    it "is the source's fields, in the order given" do
      assert_equal FieldsFixtures::Todo.fields.reverse, fields.picked(FieldsFixtures::Todo, %i[done title])
    end

    it "refuses a field the source doesn't have, suggesting the closest when there is one" do
      assert_equal(
        [
          'FieldsFixtures::Todo has no field titel. Did you mean :title?',
          'FieldsFixtures::Todo has no field colour.'
        ],
        %i[titel colour].map { |name| pick_refusal(FieldsFixtures::Todo, [name]) }
      )
    end
  end

  describe '.refusal' do
    it 'refuses nothing without a value, or without limits' do
      assert_equal [nil, nil], [fields.refusal(build(length: 1..), nil), fields.refusal(build, 'Buy milk')]
    end

    it 'says how long a value must be' do
      field = build(words.nullable([:integer]), length: 2..)

      assert_equal(
        [nil, 'expected a length of at least 2, got 1'],
        [[1, 2], [1]].map { |value| fields.refusal(field, value) }
      )
    end

    it 'counts the characters of a string and the bytes of bytes' do
      assert_equal(
        [nil, 'expected a length of at most 1, got 2'],
        %i[string bytes].map { |type| fields.refusal(build(type, length: ..1), 'é') }
      )
    end

    it 'says what a number must be, writing a decimal as a request does' do
      ratio = build(:decimal, range: 1..1)

      assert_equal(
        [nil, 'expected 1, got 1.5'],
        [BigDecimal(1), BigDecimal('1.5')].map { |value| fields.refusal(ratio, value) }
      )
    end
  end
end
