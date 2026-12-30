# frozen_string_literal: true

require 'test_helper'

describe Skyward::Core::Types::DataBuilder do
  let(:builder) { Skyward::Core::Types::DataBuilder.new }
  let(:todo) do
    Skyward.data do
      field :title, :string, description: 'What needs doing.'
      field :done, :boolean, description: "Whether it's done."
    end
  end

  describe '#field' do
    it 'adds the field' do
      builder.field(:title, :string, description: 'What needs doing.')

      assert_equal todo.fields.take(1), builder.fields
    end

    it "adds a field that isn't given a description" do
      builder.field(:title, :string)

      assert_equal [nil], builder.fields.map(&:description)
    end

    it "names the field in what's wrong with it" do
      assert_raises_with_message(
        ArgumentError,
        "Skyward.data field :title: :strng isn't a type. Did you mean :string?"
      ) { builder.field(:title, :strng, description: 'What needs doing.') }
    end
  end

  describe '#pick' do
    it "adds the source's fields" do
      builder.pick(todo, :done)

      assert_equal todo.fields.drop(1), builder.fields
    end

    it "names the fields in what's wrong with them" do
      builder.pick(todo, :title)

      assert_raises_with_message(
        ArgumentError,
        'Skyward.data pick :title, :done: it already has a field title. Define each field once'
      ) { builder.pick(todo, :title, :done) }
    end
  end
end
