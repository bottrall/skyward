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

  def assert_refuses(message, ...) = assert_raises_with_message(ArgumentError, message) { build(...) }

  describe '.build' do
    it "refuses a name that isn't a Symbol a keyword can have" do
      ['title', :Title, :'due-on'].each do |name|
        assert_refuses("a field's name must be a Symbol, such as :title", name:)
      end
    end

    it 'refuses a name Ruby keeps for itself' do
      %i[initialize _1].each { |name| assert_refuses('Ruby keeps that name for itself', name:) }
    end

    it "refuses a description that isn't a String, or is blank" do
      { 1 => '1', ' ' => '" "' }.each do |description, written|
        assert_refuses("description: must say what the field is, not #{written}", description:)
      end
    end

    it "refuses length: for a type that has none, even though it's nullable" do
      [:integer, words.nullable(:integer), words.enum('a')].each do |type|
        assert_refuses('length: is only for a :string, :bytes or list field', type, length: 1..2)
      end
    end

    it "refuses range: for a type that isn't a number" do
      [:string, [:integer]].each { |type| assert_refuses('range: is only for a number', type, range: 1..2) }
    end

    it "refuses limits that aren't a Range of Integers with an end" do
      [5, 1.5..2, nil..nil, 'a'..'b'].each do |length|
        assert_refuses("length: must be a Range of Integers, such as 1..200, not #{length.inspect}", length:)
      end
    end

    it 'refuses limits that nothing fits' do
      { 'length: 3..1 is empty' => [:string, { length: 3..1 }],
        'range: 1...1 is empty' => [:integer, { range: 1...1 }] }
        .each do |message, (type, limits)|
        assert_refuses(message, type, **limits)
      end
    end

    it 'refuses a range that leaves out its end for a number with a fraction' do
      { float: 0...1, decimal: ...5, words.nullable(:float) => 0...1 }.each do |type, range|
        assert_refuses(
          "range: must include its end for a :float or a :decimal, such as 0..1, not #{range.inspect}", type, range:
        )
      end
    end

    it "refuses a default or an example that doesn't fit the type" do
      {
        'default: must be Integer?, not "1"' => [words.nullable(:integer), { default: '1' }],
        'default: must be String, not ["a"]' => [:string, { default: ['a'] }],
        'example: must be Array[String], not [1]' => [[:string], { example: [1] }],
        'default: must be Integer (-32768 to 32767), not 32768' => [:int16, { default: 32_768 }],
        'example: must be String (a UUID), not "1"' => [:uuid, { example: '1' }]
      }.each { |message, (type, options)| assert_refuses(message, type, **options) }
    end

    it 'refuses a default or an example outside its own limits' do
      {
        'expected a length of 1 to 3, got 0' => [:string, { length: 1..3, default: '' }],
        'expected at most 5, got 6' => [:integer, { range: ..5, example: 6 }]
      }.each do |reason, (type, options)|
        assert_refuses("its default: and example: must fit its own limits: #{reason}", type, **options)
      end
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

    it "has no description when it isn't given one" do
      assert_nil fields.build(:title, :string).description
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
    it 'refuses a field with the name of another, however often' do
      [2, 3].each do |times|
        assert_raises_with_message(ArgumentError, 'it already has a field title. Define each field once') do
          fields.joined([], [build] * times)
        end
      end
    end

    it 'is every field, in a frozen array' do
      title = build
      done = build(name: :done)
      joined = fields.joined([title], [done])

      assert_equal [[title, done], true], [joined, joined.frozen?]
    end
  end

  describe '.picked' do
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
      { titel: 'titel. Did you mean :title?', colour: 'colour.' }.each do |name, ending|
        assert_raises_with_message(ArgumentError, "FieldsFixtures::Todo has no field #{ending}") do
          fields.picked(FieldsFixtures::Todo, [name])
        end
      end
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
