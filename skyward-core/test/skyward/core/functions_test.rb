# frozen_string_literal: true

require 'test_helper'

describe Skyward::Core::Functions do
  describe '#data' do
    it 'refuses to run without a block' do
      assert_raises_with_message(ArgumentError, 'Skyward.data takes a block that defines its fields') { Skyward.data }
    end

    it 'refuses a block that defines no field' do
      assert_raises_with_message(ArgumentError, 'Skyward.data needs at least one field') { Skyward.data { nil } }
    end

    it 'defines a class with the fields of its block' do
      todo = Skyward.data { field :title, :string, description: 'What needs doing.' }

      assert_equal 'Buy milk', todo.new(title: 'Buy milk').title
    end
  end
end
