# frozen_string_literal: true

module Skyward::ORM::CLI::Scaffold::Source
  extend self

  SINGULAR = /ies\z|sses\z|(?<!s)s\z/ #: Regexp
  SINGULARS = { 'ies' => 'y', 'sses' => 'ss' }.freeze #: Hash[String, String]

  QUOTED = /'((?:[^']|'')*)'/ #: Regexp
  LITERAL = /\A#{QUOTED}\z/ #: Regexp
  QUOTED_HEX = /(\h*)'\z/ #: Regexp
  ISO_DATE = /\A(\d{4})-(\d{2})-(\d{2})\z/ #: Regexp
  SQLITE_TIME = /\A(\d{4}-\d{2}-\d{2}) (?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d{1,6})?\z/ #: Regexp

  BOOLS = { 'true' => true, 'false' => false, '1' => true, '0' => false }.freeze #: Hash[String, bool]

  ENUM = Skyward::ORM::Tables::Column.new(
    name: :enum, type: :enum, nullable: false, union: [], element: nil
  ) #: Skyward::ORM::Tables::Column

  PARENTHESIZED = /\A\((.*)\)\z/m #: Regexp

  CHECK = /\ACHECK\s*\((.*)\)\z/im #: Regexp

  CAST = /::[a-z ]+(?:\[\])?/ #: Regexp
  PUNCTUATION = /[\s()\[\],"]/ #: Regexp
  LIST_OPERATORS = %w[IN =ANYARRAY].freeze #: Array[String]

  PLAIN_INDEX = /\ACREATE\s+(?:UNIQUE\s+)?INDEX\s.*?\sON\s+[^\s(]+\s*(?:USING\s+btree\s+)?\(([^()]*)\)\z/im #: Regexp

  REFERENCED_COLUMNS = /\bREFERENCES\s+(?:"(?:[^"]|"")*"|[^\s(]+)\s*(?:\(([^)]*)\))?/i #: Regexp

  DROPPED = "  # `skyward migration` will drop these defaults, since no value of the column's type reads as them:\n" #: String
  KEPT = "  # `skyward migration` will keep these as they are, since a table class can't declare them:\n" #: String
  REWRITTEN = '`skyward migration` will rewrite these defaults once, as the values below, since SQLite keeps each ' \
              'as it was written: ' #: String

  Default = Data.define(
    :column, #: Skyward::ORM::Catalog::Column
    :ruby, #: String?
    :round_trips #: bool
  )

  # @rbs table: Skyward::ORM::Catalog::Table
  # @rbs tables: Array[Skyward::ORM::Catalog::Table]
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs classes: Array[singleton(Skyward::ORM::Record)]
  # @rbs return: String
  def text(table, tables, adapter, classes)
    checks = table.constraints.select { |constraint| constraint.kind == :check }
    unions = table.columns.to_h { |column| [column.name, symbol_union(column, checks, adapter)] }.compact
    typed_columns = table.columns.to_h { |column| [column, typed_column(column, unions[column.name]&.last, adapter)] }
    refined = typed_columns.values.map(&:type).intersect?(Skyward::ORM::Tables::ColumnTypes::REFINEMENTS.values)
    [
      "# rbs_inline: enabled\n",
      ("# @rbs use Skyward::ORM::*\n" if refined),
      "\nclass #{class_name(table.name)} < Skyward::ORM::Record\n",
      "  table #{literal(table.name)}\n",
      *declarations(table, tables, adapter, classes, checks - unions.values.map(&:first), typed_columns),
      "\n  # @dynamic #{table.columns.map(&:name).join(', ')}\n",
      *readers(typed_columns),
      "end\n"
    ].compact.join
  end

  # @rbs table: Symbol
  # @rbs return: String
  def class_name(table)
    table.name.split('_').map(&:capitalize).join.sub(SINGULAR) { |ending| SINGULARS.fetch(ending, '') }
  end

  # @rbs table: Skyward::ORM::Catalog::Table?
  # @rbs return: Array[Symbol]
  def primary_key(table) = table&.constraints&.find { |constraint| constraint.kind == :primary_key }&.columns || []

  private

  # @rbs column: Skyward::ORM::Catalog::Column
  # @rbs symbols: Array[Symbol]?
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: Skyward::ORM::Tables::Column
  def typed_column(column, symbols, adapter)
    untyped = Skyward::ORM::Tables::Column.new(
      name: column.name, type: :untyped, nullable: column.nullable, union: [], element: nil
    )
    return untyped.with(type: :enum, union: symbols) if symbols

    type = adapter.column_type(column.type)
    return untyped.with(type:) if type

    arrays = Skyward::ORM::Tables::ColumnTypes::ELEMENTS.map { |element| untyped.with(type: :array, element:) }
    arrays.find { |array| adapter.compatible?(array, column.type) } || untyped
  end

  # @rbs table: Skyward::ORM::Catalog::Table
  # @rbs tables: Array[Skyward::ORM::Catalog::Table]
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs classes: Array[singleton(Skyward::ORM::Record)]
  # @rbs checks: Array[Skyward::ORM::Catalog::Constraint]
  # @rbs typed_columns: Hash[Skyward::ORM::Catalog::Column, Skyward::ORM::Tables::Column]
  # @rbs return: Array[String]
  def declarations(table, tables, adapter, classes, checks, typed_columns)
    key = primary_key(table).fetch(0)
    references, unreferenced = table.constraints.select { |constraint| constraint.kind == :foreign_key }
                                    .partition { |constraint| declarable_reference?(constraint, tables) }
    column_checks, unchecked = checks.partition { |check| check.columns.one? }
    plain, unindexed = table.indexes.partition { |index| plain?(index) }
    unique_indexes, indexes = plain.partition(&:unique)
    defaults = typed_columns.filter_map { |found, column| default(found, column.type, adapter) }
    declared, unread = defaults.partition(&:ruby)
    rewritten = declared.reject(&:round_trips).map { |default| default.column.name }
    assignments = declared.map { |default| "#{default.column.name}: #{default.ruby}" }
    [
      *listed(DROPPED, unread.map(&:column)),
      *listed(KEPT, unreferenced + unchecked + unindexed),
      ("  primary_key #{literal(key)}\n" unless key == :id),
      *references.flat_map { |reference| reference(table.name, reference, classes) },
      (comment("#{REWRITTEN}#{rewritten.join(', ')}") unless rewritten.empty?),
      ("  default #{assignments.join(', ')}\n" unless declared.empty?),
      *table.constraints.filter_map { |constraint| columns('unique', constraint) if constraint.kind == :unique },
      *unique_indexes.flat_map do |index|
        [
          comment(
            "`skyward migration` will add a unique constraint on the same columns as the index #{index.name}, " \
            'and keep the index.'
          ),
          columns('unique', index)
        ]
      end,
      *column_checks.map do |check|
        "  check #{literal(check.columns.fetch(0))}, Skyward.sql(#{literal(rule(check))})\n"
      end,
      *indexes.map { |index| columns('index', index) }
    ].compact
  end

  # @rbs heading: String
  # @rbs undeclared: Array[Skyward::ORM::Catalog::Column | Skyward::ORM::Catalog::Constraint | Skyward::ORM::Catalog::Index]
  # @rbs return: Array[String]
  def listed(heading, undeclared)
    return [] if undeclared.empty?

    [heading, *undeclared.map { |undeclarable| comment(definition(undeclarable), '  #   ') }]
  end

  # @rbs typed_columns: Hash[Skyward::ORM::Catalog::Column, Skyward::ORM::Tables::Column]
  # @rbs return: Array[String]
  def readers(typed_columns)
    width = typed_columns.each_value.map { |column| column.name.length }.max.to_i
    typed_columns.flat_map do |found, column|
      name = column.name
      untyped = if found.type.empty? then "#{name} has no SQL type, so it's untyped."
                else "#{name} is #{found.type}, which has no column type, so it's untyped."
                end
      [
        (comment(untyped) if column.type == :untyped),
        "  attr_reader :#{name.name.ljust(width)}  #: #{Skyward::ORM::Tables::Values.written(column, 'untyped')}\n"
      ].compact
    end
  end

  # @rbs column: Skyward::ORM::Catalog::Column
  # @rbs checks: Array[Skyward::ORM::Catalog::Constraint]
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: [Skyward::ORM::Catalog::Constraint, Array[Symbol]]?
  def symbol_union(column, checks, adapter)
    return unless adapter.column_type(column.type) == :string && adapter.compatible?(ENUM, column.type)

    found = checks.find do |check|
      rule = rule(check)
      residue = rule.gsub(QUOTED, '').gsub(CAST, '').gsub(PUNCTUATION, '').upcase
      check.columns == [column.name] && rule.match?(QUOTED) &&
        LIST_OPERATORS.any? { |operator| residue == "#{column.name.upcase}#{operator}" }
    end
    return unless found

    symbols = rule(found).scan(QUOTED).map { |(value)| value.to_s.gsub("''", "'").to_sym }
    [found, symbols]
  end

  # @rbs column: Skyward::ORM::Catalog::Column
  # @rbs type: Skyward::ORM::Tables::column_type
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: Default?
  def default(column, type, adapter)
    sql = column.default
    return if sql.nil? || sql == Skyward::ORM::Migrations::Diff::NULL

    read = values(sql, type, adapter)
    literal = read.filter_map do |value|
      written = Skyward::ORM::Migrations::Definitions.value_default(adapter, type, value, adapter.encode(value))
      ruby(value) if written == sql
    end.first
    return Default.new(column:, ruby: literal, round_trips: true) if literal

    expression = [sql, sql[PARENTHESIZED, 1]].compact.find { |candidate| adapter.default_expression(candidate) == sql }
    return Default.new(column:, ruby: "Skyward.sql(#{literal(expression)})", round_trips: true) if expression

    Default.new(column:, ruby: (ruby(read.first) unless read.empty?), round_trips: false)
  end

  # @rbs sql: String
  # @rbs type: Skyward::ORM::Tables::column_type
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: Array[untyped]
  def values(sql, type, adapter)
    string = sql[LITERAL, 1]&.gsub("''", "'")
    integer = Integer(sql, 10, exception: false)
    float = Float(sql, exception: false)
    case type
    when :integer, :int32, :int16 then [integer]
    when :float then [integer, float]
    when :bool then [BOOLS[sql.downcase]]
    when :string, :uuid then [string]
    when :bytes then [bytes(sql, adapter)]
    when :enum then [string&.to_sym]
    when :date then [date(string)]
    when :time then [time(string)]
    when :decimal then [Skyward::ORM::Adapters.read_decimal(string || sql)]
    when :untyped then [integer, float, string]
    else [] #: Array[untyped]
    end.compact
  end

  # @rbs sql: String
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: String?
  def bytes(sql, adapter)
    read = [sql[QUOTED_HEX, 1].to_s].pack('H*')
    read if adapter.bytes_literal(read).casecmp?(sql)
  end

  # @rbs string: String?
  # @rbs return: Date?
  def date(string)
    match = string&.match(ISO_DATE)
    return unless match

    year, month, day = match.captures.map(&:to_i) #: [Integer, Integer, Integer]
    Date.new(year, month, day) if Date.valid_date?(year, month, day)
  end

  # @rbs string: String?
  # @rbs return: Time?
  def time(string)
    Time.new(string, in: 'UTC') if string && date(string[SQLITE_TIME, 1])
  end

  # @rbs value: untyped
  # @rbs return: String
  def ruby(value)
    case value
    when BigDecimal then "BigDecimal(#{literal(Skyward::ORM::Adapters.decimal_text(value))})"
    when Date then "Date.new(#{value.year}, #{value.month}, #{value.day})"
    when Time
      parts = [value.year, value.month, value.day, value.hour, value.min, value.sec,
               (value.usec unless value.usec.zero?)]
      "Time.utc(#{parts.compact.join(', ')})"
    else literal(value)
    end
  end

  # @rbs value: untyped
  # @rbs return: String
  def literal(value)
    case value
    when String then single_quotable?(value) ? "'#{value}'" : value.inspect
    when Symbol
      written = value.inspect
      written.start_with?(':"') && single_quotable?(value.name) ? ":'#{value.name}'" : written
    else value.inspect
    end
  end

  # @rbs text: String
  # @rbs return: bool
  def single_quotable?(text) = !text.match?(/['\\]/) && text.match?(/\A[[:print:]]*\z/)

  # @rbs constraint: Skyward::ORM::Catalog::Constraint
  # @rbs tables: Array[Skyward::ORM::Catalog::Table]
  # @rbs return: bool
  def declarable_reference?(constraint, tables)
    key = primary_key(tables.find { |table| table.name == constraint.references })
    listed = constraint.definition[REFERENCED_COLUMNS, 1]&.split(',')&.map { |column| column.strip.delete('"').to_sym }
    constraint.columns.one? && key.one? && (listed.nil? || listed == key)
  end

  # @rbs table: Symbol
  # @rbs constraint: Skyward::ORM::Catalog::Constraint
  # @rbs classes: Array[singleton(Skyward::ORM::Record)]
  # @rbs return: Array[String]
  def reference(table, constraint, classes)
    referenced = constraint.references #: Symbol
    owner = classes.find { |klass| klass.table_name == referenced }
    action = constraint.definition[Skyward::ORM::Migrations::Diff::ON_DELETE, 1].to_s.downcase.split.join('_')
    on_delete = ", on_delete: :#{action}" unless ['', 'no_action'].include?(action)
    line = "  references #{literal(constraint.columns.fetch(0))}, #{owner || class_name(referenced)}#{on_delete}\n"
    return [line] if owner || referenced == table

    [comment("#{referenced} has no class yet. Scaffold it too: skyward scaffold #{referenced}"), line]
  end

  # @rbs index: Skyward::ORM::Catalog::Index
  # @rbs return: bool
  def plain?(index)
    keys = index.definition[PLAIN_INDEX, 1]
    !keys.nil? && keys.split(',').map { |key| key.strip.delete('"') } == index.columns.map(&:name)
  end

  # @rbs check: Skyward::ORM::Catalog::Constraint
  # @rbs return: String
  def rule(check) = check.definition[CHECK, 1].to_s

  # @rbs declaration: String
  # @rbs key: Skyward::ORM::Catalog::Constraint | Skyward::ORM::Catalog::Index
  # @rbs return: String
  def columns(declaration, key) = "  #{declaration} #{key.columns.map { |column| literal(column) }.join(', ')}\n"

  # @rbs text: String
  # @rbs prefix: String
  # @rbs return: String
  def comment(text, prefix = '  # ') = "#{text.gsub(/^/, prefix)}\n"

  # @rbs undeclarable: Skyward::ORM::Catalog::Column | Skyward::ORM::Catalog::Constraint | Skyward::ORM::Catalog::Index
  # @rbs return: String
  def definition(undeclarable)
    case undeclarable
    when Skyward::ORM::Catalog::Column then "#{undeclarable.name} DEFAULT #{undeclarable.default}"
    when Skyward::ORM::Catalog::Index then undeclarable.definition
    else [("CONSTRAINT #{undeclarable.name}" if undeclarable.name), undeclarable.definition].compact.join(' ')
    end
  end
end
