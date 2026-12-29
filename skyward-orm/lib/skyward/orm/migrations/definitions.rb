# frozen_string_literal: true

module Skyward::ORM::Migrations::Definitions
  extend self

  ON_DELETE = {
    cascade: 'CASCADE',
    restrict: 'RESTRICT',
    set_null: 'SET NULL',
    set_default: 'SET DEFAULT',
    no_action: 'NO ACTION'
  }.freeze #: Hash[Skyward::ORM::Tables::on_delete, String]

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs columns: Array[Skyward::ORM::Tables::Column]
  # @rbs return: Array[Skyward::ORM::Catalog::Constraint]
  def constraints(klass, columns)
    schema = klass.schema
    table = klass.table_name
    on_columns = columns.flat_map do |column|
      name = column.name
      references = schema.references.select { |reference| reference.column == name }
      [
        (if schema.primary_key == name
           constraint("#{table}_pkey", :primary_key, [name], "PRIMARY KEY (#{quote(name)})")
         end),
        (unique(table, [name]) if schema.uniques.include?([name])),
        *checks(table, column, schema.checks),
        *references.map { |reference| reference(table, reference) }
      ].compact
    end
    on_columns + schema.uniques.reject(&:one?).map { |columns| unique(table, columns) }
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs return: Array[Skyward::ORM::Catalog::Index]
  def indexes(klass)
    table = klass.table_name
    klass.schema.indexes.map do |columns|
      name = name(table, columns, 'index')
      Skyward::ORM::Catalog::Index.new(
        name:,
        columns:,
        unique: false,
        definition: "CREATE INDEX #{quote(name)} ON #{quote(table)} (#{Skyward::ORM::Statements.quote_list(columns)})"
      )
    end
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: String?
  def default(klass, column, adapter)
    defaults = klass.schema.defaults
    return unless defaults.key?(column.name)

    value = defaults.fetch(column.name)
    case value
    when Skyward::ORM::Tables::SQL then adapter.default_expression(value.expression)
    else value_default(adapter, column.type, value, Skyward::ORM::Statements.encode(adapter, column, value))
    end
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs type: Skyward::ORM::Tables::column_type?
  # @rbs value: untyped
  # @rbs encoded: untyped
  # @rbs return: String
  def value_default(adapter, type, value, encoded)
    if value.nil? then literal(value)
    elsif type == :bytes then adapter.bytes_literal(value)
    elsif type == :decimal && value.finite? then adapter.finite_decimal_default(encoded)
    else literal(encoded)
    end
  end

  # @rbs constraint: Skyward::ORM::Catalog::Constraint
  # @rbs return: String
  def inline(constraint)
    clause = case constraint.kind
             when :primary_key then 'PRIMARY KEY'
             when :unique then 'UNIQUE'
             when :check then constraint.definition
             else constraint.definition.delete_prefix("FOREIGN KEY (#{quote(constraint.columns.fetch(0))}) ")
             end
    "CONSTRAINT #{quote(constraint.name.to_s)} #{clause}"
  end

  # @rbs value: untyped
  # @rbs return: String
  def literal(value)
    case value
    when nil then 'NULL'
    when String then "'#{value.gsub("'", "''")}'"
    when Integer, Float, true, false then value.to_s
    else literal(value.to_s)
    end
  end

  private

  # @rbs name: String
  # @rbs kind: Skyward::ORM::Catalog::constraint_kind
  # @rbs columns: Array[Symbol]
  # @rbs definition: String
  # @rbs references: Symbol?
  # @rbs return: Skyward::ORM::Catalog::Constraint
  def constraint(name, kind, columns, definition, references = nil)
    Skyward::ORM::Catalog::Constraint.new(name:, kind:, columns:, references:, definition:)
  end

  # @rbs table: Symbol
  # @rbs columns: Array[Symbol]
  # @rbs return: Skyward::ORM::Catalog::Constraint
  def unique(table, columns)
    constraint(name(table, columns, 'key'), :unique, columns, "UNIQUE (#{Skyward::ORM::Statements.quote_list(columns)})")
  end

  # @rbs table: Symbol
  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs checks: Array[Skyward::ORM::Tables::Check]
  # @rbs return: Array[Skyward::ORM::Catalog::Constraint]
  def checks(table, column, checks)
    name = column.name
    values = column.union.map { |value| literal(value) }.join(', ')
    checked = Skyward::ORM::Tables::ColumnTypes::UNIONS.include?(column.type)
    type_rules = checked ? ["#{quote(name)} IN (#{values})"] : [] #: Array[String]
    declared_rules = checks.filter_map { |check| rule(name, check.rule) if check.column == name }
    (type_rules + declared_rules).map.with_index do |rule, index|
      constraint("#{table}_#{name}_check#{index unless index.zero?}", :check, [name], "CHECK (#{rule})")
    end
  end

  # @rbs column: Symbol
  # @rbs rule: Skyward::ORM::Tables::SQL | Skyward::ORM::Tables::Length
  # @rbs return: String
  def rule(column, rule)
    case rule
    when Skyward::ORM::Tables::SQL then rule.expression
    else length(column, rule)
    end
  end

  # @rbs column: Symbol
  # @rbs length: Skyward::ORM::Tables::Length
  # @rbs return: String
  def length(column, length)
    min = length.min
    max = length.max
    measured = "length(#{quote(column)})"
    if min && max then "#{measured} BETWEEN #{min} AND #{max}"
    elsif min then "#{measured} >= #{min}"
    else "#{measured} <= #{max}"
    end
  end

  # @rbs table: Symbol
  # @rbs reference: Skyward::ORM::Tables::Reference
  # @rbs return: Skyward::ORM::Catalog::Constraint
  def reference(table, reference)
    column = reference.column
    on_delete = reference.on_delete
    parent = reference.table.table_name
    constraint(
      "#{table}_#{column}_fkey",
      :foreign_key,
      [column],
      "FOREIGN KEY (#{quote(column)}) REFERENCES #{quote(parent)}" \
      "#{" ON DELETE #{ON_DELETE.fetch(on_delete)}" if on_delete}",
      parent
    )
  end

  # @rbs name: Symbol | String
  # @rbs return: String
  def quote(name) = Skyward::ORM::Statements.quote(name)

  # @rbs table: Symbol
  # @rbs columns: Array[Symbol]
  # @rbs suffix: String
  # @rbs return: String
  def name(table, columns, suffix) = "#{table}_#{columns.join('_')}_#{suffix}"
end
