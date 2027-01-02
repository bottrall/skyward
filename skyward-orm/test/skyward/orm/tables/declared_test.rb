# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/tables/tables_fixtures'

module DeclaredFixtures
  class Abstract < Skyward::ORM::Record
  end

  class Note < Skyward::ORM::Record
    table :notes

    field :id, :integer, description: 'The id.'
    field :kind, enum(:memo, :plan), description: 'What sort of note it is.', default: :memo
    field :weight, nullable(:float), description: 'Its weight.'
    field :tags, [:string], description: 'Its tags.'
  end
end

describe Skyward::ORM::Tables::Declared do
  define_method(:declared) do |klass|
    Skyward::ORM::Tables::Declared.declarations([klass]).map { |declaration| [declaration.klass, declaration.body] }
  end

  describe '.declarations' do
    it 'has nothing to add to a class with no fields' do
      assert_equal [[DeclaredFixtures::Abstract, []]], declared(DeclaredFixtures::Abstract)
    end

    it "types a table class's rows, queries and writes" do
      note = '::DeclaredFixtures::Note'
      kind = ':memo | :plan'
      names = ':id | :kind | :weight | :tags'
      query = '::Skyward::ORM::Queries::Clauses[untyped]'
      matches = "?id: ::Integer | ::Array[::Integer] | ::Range[(::Integer)?] | #{query}, " \
                "?kind: #{kind} | ::Array[#{kind}] | ::Range[(#{kind})?] | #{query}, " \
                '?weight: (::Float | ::Integer)? | ::Array[(::Float | ::Integer)?] | ' \
                "::Range[(::Float | ::Integer)?] | #{query}, " \
                '?tags: nil'
      conditions = "?(::String | ::Skyward::ORM::Expression[bool] | #{query})? condition, *untyped values, #{matches}"
      orders = "*(#{names} | ::Skyward::ORM::Expression[untyped] | " \
               "::Skyward::ORM::Queries::Terms::Ordering | #{query}) columns, " \
               '?id: :asc | :desc, ?kind: :asc | :desc, ?weight: :asc | :desc, ?tags: :asc | :desc'
      weight = 'weight: (::Float | ::Integer)?'
      values = "?id: ::Integer, ?kind: #{kind}, ?#{weight}, tags: ::Array[::String]"
      changes = "?id: ::Integer, ?kind: #{kind}, ?#{weight}, ?tags: ::Array[::String]"
      row = "id: ::Integer, kind: #{kind}, weight: ::Float?, tags: ::Array[::String]"
      select = 'def select: [S] (::Skyward::ORM::_Row[S] row, ' \
               "**::String | ::Skyward::ORM::Expression[untyped] | #{query} expressions) -> Rows[S]"
      expressions = { id: '::Integer', kind:, weight: '::Float | ::Integer', tags: 'bot' }.map do |name, type|
        "(#{name.inspect}) -> ::Skyward::ORM::Expression[#{type}]"
      end
      joined = '(::Skyward::ORM::Queries::joinable table, ' \
               "?(::String | ::Skyward::ORM::Expression[bool] | #{query})? condition, " \
               '*untyped values, **::Symbol on) -> Query'
      reads = lambda do |found|
        [
          "  def where: (#{conditions}) -> self",
          "  def exclude: (#{conditions}) -> self",
          "  def or: (#{conditions}) -> self",
          "  def having: (#{conditions}) -> self",
          "  def order: (#{orders}) -> self",
          "  def group: (*(#{names} | ::Skyward::ORM::Expression[untyped]) columns) -> self",
          "  def find_by: (#{matches}) -> #{found}",
          "  #{select}"
        ]
      end
      conflicts = lambda do |skipping, updating|
        [
          "  def on_conflict_do_nothing: (*(#{names}) columns) -> #{skipping}",
          "  def on_conflict_do_update: (*(#{names}) columns, set: ::Array[#{names}]) -> #{updating}"
        ]
      end
      expected = [
        "type kind = #{kind}",
        'module Fields',
        '  attr_reader id: ::Integer',
        "  attr_reader kind: #{kind}",
        '  attr_reader weight: ::Float?',
        '  attr_reader tags: ::Array[::String]',
        "  def with: (#{row.gsub(/(\w+: )(?=[:(])/, '?\\1')}) -> #{note}",
        "  def to_h: () -> { #{row} }",
        'end',
        'include Fields',
        "class Query < ::Skyward::ORM::Query[#{note}]",
        *reads.call("#{note}?"),
        "  def update: (#{changes}) -> ::Skyward::ORM::Writes::Modification[#{note}]",
        'end',
        'class Rows[R] < ::Skyward::ORM::Projection[R]',
        *reads.call('R?'),
        'end',
        "class Insertion[Skipped] < ::Skyward::ORM::Writes::Insertion[#{note}, Skipped]",
        *conflicts.call('Insertion[nil]', 'Insertion[bot]'),
        'end',
        "class BulkInsertion < ::Skyward::ORM::Writes::BulkInsertion[#{note}]",
        *conflicts.call('BulkInsertion', 'BulkInsertion'),
        'end',
        'module Table',
        "  def []: #{expressions.join(' | ')}",
        '  def all: () -> Query',
        "  def join: #{joined}",
        "  def left_join: #{joined}",
        '  def cross_join: (::Skyward::ORM::Queries::joinable table) -> Query',
        "  def where: (#{conditions}) -> Query",
        "  def exclude: (#{conditions}) -> Query",
        "  def order: (#{orders}) -> Query",
        '  def with: (*::Skyward::ORM::Queries::Named[untyped] queries) -> Query',
        "  def find_by: (#{matches}) -> #{note}?",
        "  #{select}",
        "  def insert: (#{values}) -> Insertion[bot]",
        '  def insert_all: (::Array[::Hash[::Symbol, untyped]] rows) -> BulkInsertion',
        'end',
        'extend Table',
        "def self.new: (#{row}) -> instance"
      ]

      assert_equal [[DeclaredFixtures::Note, expected]], declared(DeclaredFixtures::Note)
    end
  end
end
