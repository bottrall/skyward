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
      matches = '?id: ::Integer | ::Array[::Integer] | ::Range[(::Integer)?], ' \
                "?kind: #{kind} | ::Array[#{kind}] | ::Range[(#{kind})?], " \
                '?weight: (::Float | ::Integer)? | ::Array[(::Float | ::Integer)?] | ' \
                '::Range[(::Float | ::Integer)?], ' \
                '?tags: nil'
      conditions = "?::String? sql, *untyped values, #{matches}"
      orders = "*(#{names}) columns, " \
               '?id: :asc | :desc, ?kind: :asc | :desc, ?weight: :asc | :desc, ?tags: :asc | :desc'
      weight = 'weight: (::Float | ::Integer)?'
      values = "?id: ::Integer, ?kind: #{kind}, ?#{weight}, tags: ::Array[::String]"
      changes = "?id: ::Integer, ?kind: #{kind}, ?#{weight}, ?tags: ::Array[::String]"
      row = "id: ::Integer, kind: #{kind}, weight: ::Float?, tags: ::Array[::String]"
      into = 'def into: [S] (::Skyward::ORM::_Row[S] row, **::String expressions) -> Rows[S]'
      any = 'singleton(::Skyward::ORM::Record)'
      reads = lambda do |found|
        [
          "  def where: (#{conditions}) -> self",
          "  def exclude: (#{conditions}) -> self",
          "  def or: (#{conditions}) -> self",
          "  def order: (#{orders}) -> self",
          "  def group: (*(#{names}) columns) -> self",
          "  def find_by: (#{matches}) -> #{found}",
          "  #{into}"
        ]
      end
      inserts = lambda do |one, maybe, many|
        [
          "  def insert: (#{values}) -> (#{one} | ::Skyward::ORM::Violation)",
          "  def insert!: (#{values}) -> #{one}",
          "  def on_conflict_do_nothing: (*(#{names}) columns) -> Insertion[#{maybe}, #{many}]",
          "  def on_conflict_do_update: (*(#{names}) columns, set: ::Array[#{names}]) -> Insertion[#{one}, #{many}]"
        ]
      end
      updates = lambda do |changed|
        [
          "  def update: (#{changes}) -> (#{changed} | ::Skyward::ORM::Violation)",
          "  def update!: (#{changes}) -> #{changed}"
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
        *updates.call('::Integer'),
        'end',
        'class Rows[R] < ::Skyward::ORM::Projection[R]',
        *reads.call('R?'),
        *inserts.call('R', 'R?', '::Array[R]'),
        *updates.call('::Array[R]'),
        'end',
        'class Insertion[One, Many] < ::Skyward::ORM::Insertion[One, Many]',
        *inserts.call('One', '', '').take(2),
        'end',
        'module Table',
        '  def all: () -> Query',
        "  def join: (#{any} table, **::Symbol on) -> Query",
        "  def left_join: (#{any} table, **::Symbol on) -> Query",
        "  def where: (#{conditions}) -> Query",
        "  def exclude: (#{conditions}) -> Query",
        "  def order: (#{orders}) -> Query",
        "  def find_by: (#{matches}) -> #{note}?",
        "  #{into}",
        *inserts.call('::Integer', '::Integer', '::Integer'),
        'end',
        'extend Table',
        "def self.new: (#{row}) -> instance"
      ]

      assert_equal [[DeclaredFixtures::Note, expected]], declared(DeclaredFixtures::Note)
    end
  end
end
