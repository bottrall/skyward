# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/declared/declared_fixtures'

describe Skyward::Core::Signatures::Declared do
  signatures = Skyward::Core::Signatures
  fixtures = File.expand_path('../../../fixtures/declared', __dir__)

  describe '.text' do
    let(:text) { signatures::Declared.text([], fixtures) }

    it 'declares nothing for a directory that defines no class' do
      Dir.mktmpdir { |directory| assert_empty signatures::Declared.text([], directory) }
    end

    it 'leaves out a class in a module with no name' do
      namespace = Module.new
      namespace.const_set(:Item, Class.new)
      item = signatures::Declaration.new(klass: namespace.const_get(:Item), body: ['def held: () -> void'])

      refute_includes signatures::Declared.text([item], fixtures), 'held'
    end

    it 'leaves out each method a field replaces' do
      assert_includes text, <<~RBS
        class DeclaredFixtures::Team < ::Data
          type partial = { ?members: ::Array[::String], ?with: ::String, ?to_h: ::String }
          def self.new: (members: ::Array[::String], with: ::String, to_h: ::String) -> instance
          def self.partial: () -> ::Skyward::Core::Types::Partial
          def self.members: () -> [ :members, :with, :to_h ]
        end
      RBS
    end

    it "declares each class the directory defines, and the modules they're in, and types pick by their fields" do
      table = signatures::Declaration.new(klass: DeclaredFixtures::Table, body: ['def self.count: () -> ::Integer'])
      elsewhere = signatures::Declaration.new(klass: Skyward::Core::BootError, body: [])

      assert_equal <<~RBS, signatures::Declared.text([table, elsewhere], fixtures)
        module DeclaredFixtures
        end

        module DeclaredFixtures::Order
        end

        class DeclaredFixtures::Shop
        end

        class DeclaredFixtures::Order::Fill < ::Data
          attr_reader partial: :yes | :no
        end

        class DeclaredFixtures::Order::Fill < ::Data
          type partial = { ?partial: :yes | :no }
          def self.new: (partial: :yes | :no) -> instance
          def self.partial: () -> ::Skyward::Core::Types::Partial
          def self.members: () -> [ :partial ]
          def with: (?partial: :yes | :no) -> self
          def to_h: () -> { partial: :yes | :no }
          def members: () -> [ :partial ]
        end

        class DeclaredFixtures::Shop::Item < ::Data
          type kind = :fruit | :tool
          type labels = "on sale" | "new"
          attr_reader id: ::Integer
          attr_reader kind: :fruit | :tool
          attr_reader labels: ::Array["on sale" | "new"]
          attr_reader end: (:left | :right)?
        end

        class DeclaredFixtures::Shop::Item < ::Data
          type partial = { ?id: ::Integer, ?kind: :fruit | :tool, ?labels: ::Array["on sale" | "new"], ?end: (:left | :right)? }
          def self.new: (id: ::Integer, ?kind: :fruit | :tool, labels: ::Array["on sale" | "new"], ?end: (:left | :right)?) -> instance
          def self.partial: () -> ::Skyward::Core::Types::Partial
          def self.members: () -> [ :id, :kind, :labels, :end ]
          def with: (?id: ::Integer, ?kind: :fruit | :tool, ?labels: ::Array["on sale" | "new"], ?end: (:left | :right)?) -> self
          def to_h: () -> { id: ::Integer, kind: :fruit | :tool, labels: ::Array["on sale" | "new"], end: (:left | :right)? }
          def members: () -> [ :id, :kind, :labels, :end ]
        end

        class DeclaredFixtures::Table < ::Object
          def self.count: () -> ::Integer
        end

        class DeclaredFixtures::Team < ::Data
          attr_reader members: ::Array[::String]
          attr_reader with: ::String
          attr_reader to_h: ::String
        end

        class DeclaredFixtures::Team < ::Data
          type partial = { ?members: ::Array[::String], ?with: ::String, ?to_h: ::String }
          def self.new: (members: ::Array[::String], with: ::String, to_h: ::String) -> instance
          def self.partial: () -> ::Skyward::Core::Types::Partial
          def self.members: () -> [ :members, :with, :to_h ]
        end

        class Skyward::Core::Types::DataBuilder
          def pick: (singleton(::DeclaredFixtures::Order::Fill) source, *(:partial) names) -> void
                  | (singleton(::DeclaredFixtures::Shop::Item) source, *(:id | :kind | :labels | :end) names) -> void
                  | (singleton(::DeclaredFixtures::Team) source, *(:members | :with | :to_h) names) -> void
                  | ...
        end
      RBS
    end

    it 'declares valid RBS' do
      assert_equal 10, RBS::Parser.parse_signature(text).last.size
    end
  end
end
