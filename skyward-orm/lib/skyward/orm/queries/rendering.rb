# frozen_string_literal: true

class Skyward::ORM::Queries::Rendering
  # @rbs @adapter: Skyward::ORM::_Adapter
  # @rbs @table: singleton(Skyward::ORM::Record)
  # @rbs @joins: Array[Skyward::ORM::Queries::Clauses::Join]
  # @rbs @placeholders: Integer

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs joins: Array[Skyward::ORM::Queries::Clauses::Join]
  # @rbs return: void
  def initialize(adapter, table, joins)
    @adapter = adapter
    @table = table
    @joins = joins
    @placeholders = 0
  end

  # @rbs return: String
  def placeholder = @adapter.placeholder(@placeholders += 1)

  # @rbs return: String?
  def unlimited = @adapter.unlimited

  # @rbs index: Integer
  # @rbs return: String
  def bind(index)
    @placeholders = [@placeholders, index].max
    @adapter.placeholder(index)
  end

  # @rbs name: Symbol
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs return: String
  def qualified(name, table = @table)
    @joins.empty? ? Skyward::ORM::Statements.quote(name) : prefixed(table, name)
  end

  # @rbs term: Skyward::ORM::Queries::Terms::term
  # @rbs return: String
  def operand(term)
    case term
    when :bound then placeholder
    when Skyward::ORM::Queries::Terms::Bound then bind(term.index)
    when Skyward::ORM::Queries::Terms::Raw then term.sql
    when Skyward::ORM::Queries::Terms::Column then column(term)
    when Skyward::ORM::Queries::Terms::Decimal then @adapter.collate_decimal(operand(term.term))
    when Skyward::ORM::Queries::Terms::Fragment then fragment(term)
    when Skyward::ORM::Queries::Terms::Aggregate then aggregate(term)
    else "(#{condition(term)})"
    end
  end

  # @rbs order: Skyward::ORM::Queries::Terms::Ordering
  # @rbs return: String
  def ordered(order) = "#{operand(order.term)} #{order.direction.upcase}"

  # @rbs conditions: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs return: String?
  def where(conditions) = ("WHERE #{conjunction(conditions)}" unless conditions.empty?)

  # @rbs return: Array[String]
  def joins
    @joins.map do |join|
      clause = "#{join.keyword} #{Skyward::ORM::Statements.quote(join.table.table_name)}"
      [clause, ("ON #{conjunction(join.conditions)}" unless join.conditions.empty?)].compact.join(' ')
    end
  end

  # @rbs conditions: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs return: String?
  def having(conditions) = ("HAVING #{conjunction(conditions)}" unless conditions.empty?)

  private

  # @rbs conditions: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs return: String
  def conjunction(conditions)
    conditions.map do |term|
      sql = condition(term)
      term.is_a?(Skyward::ORM::Queries::Terms::Disjunction) && conditions.size > 1 ? "(#{sql})" : sql
    end.join(' AND ')
  end

  # @rbs term: Skyward::ORM::Queries::Terms::term
  # @rbs return: String
  def condition(term)
    case term
    when Skyward::ORM::Queries::Terms::Comparison
      "#{operand(term.left)} #{term.operator} #{operand(term.right)}"
    when Skyward::ORM::Queries::Terms::Null then "#{operand(term.term)} IS NULL"
    when Skyward::ORM::Queries::Terms::InList then listed(term)
    when Skyward::ORM::Queries::Terms::Truth then "(#{condition(term.term)}) IS TRUE"
    when Skyward::ORM::Queries::Terms::Negation then negation(term.conditions)
    when Skyward::ORM::Queries::Terms::Conjunction then conjunction(term.conditions)
    when Skyward::ORM::Queries::Terms::Disjunction
      "#{alternative(term.left)} OR #{alternative(term.right)}"
    else operand(term)
    end
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs name: Symbol
  # @rbs return: String
  def prefixed(table, name)
    "#{Skyward::ORM::Statements.quote(table.table_name)}.#{Skyward::ORM::Statements.quote(name)}"
  end

  # @rbs term: Skyward::ORM::Queries::Terms::Column
  # @rbs return: String
  def column(term)
    return qualified(term.name, term.table) unless term.qualified

    unless Skyward::ORM::Queries::Terms.among?([@table, *@joins.map(&:table)], term.table)
      raise ArgumentError, "#{@table} can't use #{term.table}.#{term.name}, since the query doesn't join #{term.table}"
    end

    prefixed(term.table, term.name)
  end

  # @rbs term: Skyward::ORM::Queries::Terms::Aggregate
  # @rbs return: String
  def aggregate(term)
    inner = operand(term.term)
    decimal = Skyward::ORM::Queries::Terms.decimal?(term)
    sql = if term.function == :sum && decimal then @adapter.decimal_sum(inner)
          else "#{term.function}(#{inner})"
          end
    decimal ? @adapter.collate_decimal(sql) : sql
  end

  # @rbs term: Skyward::ORM::Queries::Terms::Fragment
  # @rbs return: String
  def fragment(term)
    operands = term.terms.map { |inner| operand(inner) }
    sql = Skyward::ORM::Statements::Placeholders.replace(term.sql, operands.size) { |index| operands[index - 1] }
    "(#{sql}#{"\n" if sql.include?('--')})"
  end

  # @rbs conditions: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs return: String
  def alternative(conditions)
    sql = conjunction(conditions)
    conditions.size > 1 ? "(#{sql})" : sql
  end

  # @rbs list: Skyward::ORM::Queries::Terms::InList
  # @rbs return: String
  def listed(list)
    if list.values.empty? && !list.null then '1 = 0'
    elsif list.values.empty? then "#{operand(list.term)} IS NULL"
    elsif list.null then "(#{among(list)} OR #{operand(list.term)} IS NULL)"
    else among(list)
    end
  end

  # @rbs list: Skyward::ORM::Queries::Terms::InList
  # @rbs return: String
  def among(list)
    term = operand(list.term)
    values = list.values.map { |value| operand(value) }
    "#{term} IN (#{values.join(', ')})"
  end

  # @rbs conditions: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs return: String
  def negation(conditions)
    unless conditions.all? { |term| plain?(term) }
      return "NOT (#{conjunction(conditions.map { |term| settled(term) })})"
    end

    sql = conjunction(conditions)
    unknowns = conditions.filter_map { |term| unknowable(term) }.uniq
    kept = unknowns.map { |unknown| " OR #{operand(unknown)} IS NULL" }.join
    kept.empty? ? "NOT (#{sql})" : "(NOT (#{sql})#{kept})"
  end

  # @rbs term: Skyward::ORM::Queries::Terms::term
  # @rbs return: Skyward::ORM::Queries::Terms::term
  def settled(term)
    case term
    when Skyward::ORM::Queries::Terms::Negation then term
    when Skyward::ORM::Queries::Terms::Disjunction
      term.with(left: term.left.map { |inner| settled(inner) }, right: term.right.map { |inner| settled(inner) })
    else plain?(term) && unknowable(term).nil? ? term : Skyward::ORM::Queries::Terms::Truth.new(term:)
    end
  end

  # @rbs term: Skyward::ORM::Queries::Terms::term
  # @rbs return: bool
  def plain?(term)
    case term
    when Skyward::ORM::Queries::Terms::Fragment, Skyward::ORM::Queries::Terms::Null then true
    when Skyward::ORM::Queries::Terms::Comparison
      term.left.is_a?(Skyward::ORM::Queries::Terms::Column) &&
        (term.right == :bound || term.right.is_a?(Skyward::ORM::Queries::Terms::Bound))
    when Skyward::ORM::Queries::Terms::InList then term.term.is_a?(Skyward::ORM::Queries::Terms::Column)
    else false
    end
  end

  # @rbs term: Skyward::ORM::Queries::Terms::term
  # @rbs return: Skyward::ORM::Queries::Terms::Column?
  def unknowable(term)
    column = case term
             when Skyward::ORM::Queries::Terms::Comparison then term.left
             when Skyward::ORM::Queries::Terms::InList then term.term unless term.null
             end
    column if column.is_a?(Skyward::ORM::Queries::Terms::Column) && nullable?(column)
  end

  # @rbs term: Skyward::ORM::Queries::Terms::Column
  # @rbs return: bool
  def nullable?(term)
    column = Skyward::ORM::Queries::Terms.column(term)
    left_joined = @joins.filter_map { |join| join.table if join.keyword == 'LEFT JOIN' }
    column.nullable || column.type == :untyped || Skyward::ORM::Queries::Terms.among?(left_joined, term.table)
  end
end
