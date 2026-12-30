# frozen_string_literal: true

require 'test_helper'

describe Skyward::Core::Signatures::Undeclared do
  describe '.files' do
    it 'leaves out the constants and methods the other text declares, with their comments' do
      inline = <<~RBS
        class Todos::API < Skyward::API
          Todo: untyped

          LIMIT: Integer

          @todos: untyped

          # Lists them.
          def index: () -> untyped

          def self.index: () -> untyped

          def helper: () -> untyped
        end
      RBS
      declared = <<~RBS
        class Todos::API < ::Skyward::API
          def index: () -> ::String
          type limit = 1
        end

        class Todos::API::Todo < ::Data
        end
      RBS
      left = <<~RBS
        class Todos::API < Skyward::API

          LIMIT: Integer

          @todos: untyped


          def self.index: () -> untyped

          def helper: () -> untyped
        end
      RBS

      assert_equal(
        { 'todos/api.rbs' => left },
        Skyward::Core::Signatures::Undeclared.files({ 'todos/api.rbs' => inline }, [declared], [])
      )
    end

    it 'leaves out a constant of a module the other text declares' do
      inline = "module Lists\n  List: untyped\nend\n"

      assert_equal(
        { 'lists.rbs' => "module Lists\nend\n" },
        Skyward::Core::Signatures::Undeclared.files(
          { 'lists.rbs' => inline },
          ["class Lists::List < ::Data\nend\n"],
          []
        )
      )
    end

    it 'leaves out each instance method, however it is defined, that has the name of a declared reader' do
      inline = <<~RBS
        class Todo
          def title: () -> String
          alias id key
          attr_reader notes: String
          attr_accessor list: String
          attr_writer title: String
          def self.title: () -> String
          alias self.id self.key
          attr_reader self.notes: String
          attr_accessor self.list: String
        end
      RBS
      declared = "class Todo\n#{%w[title id notes list].map { |name| "  attr_reader #{name}: ::String\n" }.join}end\n"
      left = inline.lines.values_at(0, 5..10).join

      assert_equal(
        { 'todo.rbs' => left },
        Skyward::Core::Signatures::Undeclared.files({ 'todo.rbs' => inline }, [declared], [])
      )
    end

    it 'leaves out a constant that the app reopens as a class or a module' do
      inline = "class Todos::API\n  Item: untyped\n  Pages: untyped\n  LIMIT: Integer\nend\n"
      own = ["class Todos::API::Item\nend\n", "module Todos::API::Pages\nend\n"]

      assert_equal(
        { 'todos/api.rbs' => "class Todos::API\n  LIMIT: Integer\nend\n" },
        Skyward::Core::Signatures::Undeclared.files({ 'todos/api.rbs' => inline }, [], own)
      )
    end
  end

  describe '.unaliased' do
    it 'leaves out each type the app names itself, in the same class' do
      declared = "class Todo\n  type priority = :low | :high\n  type status = :open\nend\n"
      own = ["class Todo\n  type priority = :low\nend\n", "class List\n  type status = :open\nend\n"]

      assert_equal "class Todo\n  type status = :open\nend\n",
                   Skyward::Core::Signatures::Undeclared.unaliased(declared, own)
    end
  end
end
