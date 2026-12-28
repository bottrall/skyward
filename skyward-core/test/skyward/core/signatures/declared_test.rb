# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/declared/declared_fixtures'

describe Skyward::Core::Signatures::Declared do
  signatures = Skyward::Core::Signatures
  fixtures = File.expand_path('../../../fixtures/declared', __dir__)

  describe '.text' do
    it 'declares nothing for a directory that defines no class' do
      Dir.mktmpdir { |directory| assert_empty signatures::Declared.text([], directory) }
    end

    it "declares each class the directory defines, and the modules they're in, and types pick by their fields" do
      table = signatures::Declaration.new(klass: DeclaredFixtures::Table, body: ['def self.count: () -> ::Integer'])
      elsewhere = signatures::Declaration.new(klass: Skyward::Core::BootError, body: [])

      assert_equal <<~RBS, signatures::Declared.text([table, elsewhere], fixtures)
        module DeclaredFixtures
        end

        class DeclaredFixtures::Shop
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
          def with: (?id: ::Integer, ?kind: :fruit | :tool, ?labels: ::Array["on sale" | "new"], ?end: (:left | :right)?) -> self
          def to_h: () -> { id: ::Integer, kind: :fruit | :tool, labels: ::Array["on sale" | "new"], end: (:left | :right)? }
        end

        class DeclaredFixtures::Table < ::Object
          def self.count: () -> ::Integer
        end

        class Skyward::Core::Types::DataBuilder
          def pick: (singleton(::DeclaredFixtures::Shop::Item) source, *(:id | :kind | :labels | :end) names) -> void
                  | ...
        end
      RBS
    end

    it 'declares valid RBS' do
      text = signatures::Declared.text([], fixtures)

      assert_equal 5, RBS::Parser.parse_signature(text).last.size
    end
  end
end
