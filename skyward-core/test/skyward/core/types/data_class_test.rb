# frozen_string_literal: true

require 'test_helper'

describe Skyward::Core::Types::DataClass do
  let(:todo) do
    Skyward.data do
      field :title, :string, description: 'What needs doing.'
      field :priority, enum(:low, :normal), description: 'How soon it matters.', default: :normal
      field :due_on, nullable(:date), description: 'When it should be done by.'
    end
  end

  describe '.define' do
    it 'is a Ruby Data class with the fields as its members' do
      assert_equal [Data, %i[title priority due_on]], [todo.superclass, todo.members]
    end

    it 'fills a field left out with its default, or with nil when it may be null' do
      assert_equal({ title: 'Buy milk', priority: :normal, due_on: nil }, todo.new(title: 'Buy milk').to_h)
    end

    it 'needs every other field' do
      assert_raises_with_message(ArgumentError, 'missing keyword: :title') { todo.new }
    end

    it 'keeps a nil given for a field with a default' do
      assert_nil todo.new(title: 'Buy milk', priority: nil).priority
    end

    it "fills defaults for a reopened class's own initialize, through super" do
      todo.class_eval do
        def initialize(title:, **)
          title = title.strip
          super
        end
      end

      assert_equal({ title: 'Buy milk', priority: :normal, due_on: nil }, todo.new(title: ' Buy milk ').to_h)
    end
  end

  describe '#partial' do
    it 'is the type of a Hash of some of its fields' do
      assert_equal Skyward::Core::Types::Partial.new(klass: todo), todo.partial
    end
  end

  describe '#inherited' do
    it 'refuses a subclass' do
      assert_raises_with_message(
        ArgumentError,
        "a Skyward.data class can't be subclassed. Assign it to a constant, and reopen that class to add methods"
      ) { Class.new(todo) }
    end
  end
end
