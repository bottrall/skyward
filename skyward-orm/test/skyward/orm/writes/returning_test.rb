# frozen_string_literal: true

require 'test_helper'

describe Skyward::ORM::Writes::Returning do
  violation = Skyward::ORM::Violation.new(
    kind: :unique, constraint: 'todos_title_key', columns: [:title], message: 'title is taken'
  )

  def returning(result) = Skyward::ORM::Writes::Returning.new(-> { result })

  describe '#initialize' do
    it 'performs nothing until run' do
      performed = []
      Skyward::ORM::Writes::Returning.new(-> { performed << :write })

      assert_empty performed
    end
  end

  describe '#run' do
    it 'performs the write again for each call' do
      performed = []
      writing = Skyward::ORM::Writes::Returning.new(-> { performed.push(:write).size })

      assert_equal [1, 2], [writing.run, writing.run]
    end

    it 'returns a violation' do
      assert_equal violation, returning(violation).run
    end
  end

  describe '#run!' do
    it 'raises a violation' do
      assert_raises_with_violation(violation) { returning(violation).run! }
    end

    it 'returns what run returns' do
      assert_equal 1, returning(1).run!
    end
  end
end
