# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Tables::Loaded do
  describe '.table_classes' do
    let(:base) { Class.new(Skyward::ORM::Record) }

    after { Object.send(:remove_const, :LoadedItem) if Object.const_defined?(:LoadedItem) }

    def items(name, namespace: Object)
      klass = Class.new(base) do
        table :items
        field :id, :integer, description: 'The id.'
      end
      namespace.const_set(name, klass)
    end

    it 'leaves out a class whose constant was removed' do
      items(:LoadedItem)
      Object.send(:remove_const, :LoadedItem)

      assert_equal [], Skyward::ORM::Tables::Loaded.table_classes(base)
    end

    it "leaves out a class whose constant autoloads again, and doesn't load it" do
      items(:LoadedItem)
      Object.send(:remove_const, :LoadedItem)
      Object.autoload(:LoadedItem, '/loaded_item.rb')

      assert_equal [[], '/loaded_item.rb'],
                   [Skyward::ORM::Tables::Loaded.table_classes(base), Object.autoload?(:LoadedItem)]
    end

    it 'leaves out a class whose constant now holds another' do
      items(:LoadedItem)
      Object.send(:remove_const, :LoadedItem)
      reloaded = items(:LoadedItem)

      assert_equal [reloaded], Skyward::ORM::Tables::Loaded.table_classes(base)
    end

    it 'finds a class in a module without a name' do
      nested = items(:Item, namespace: Module.new)

      assert_equal [nested], Skyward::ORM::Tables::Loaded.table_classes(base)
    end

    it 'finds a subclass with a table at any depth, under subclasses without one' do
      shared = Class.new(base)
      projects = Class.new(shared) do
        table :projects
        field :id, :integer, description: 'The id.'
      end
      archived = Class.new(projects) do
        table :archived
        field :id, :integer, description: 'The id.'
      end

      assert_equal [archived, projects].sort_by(&:to_s), Skyward::ORM::Tables::Loaded.table_classes(base)
    end

    it 'lists them by name' do
      named = [TablesFixtures::List, TablesFixtures::Todo]

      assert_equal named, Skyward::ORM::Tables::Loaded.table_classes(Skyward::ORM::Record) & named
    end
  end
end
