# frozen_string_literal: true

class Skyward::ORM::Queries::Rendering
  # @rbs @adapter: Skyward::ORM::_Adapter
  # @rbs @source: Skyward::ORM::Queries::Source
  # @rbs @joins: Array[Skyward::ORM::Queries::Clauses::Join]
  # @rbs @outer: Skyward::ORM::Queries::Rendering?
  # @rbs @placeholders: Integer

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs source: Skyward::ORM::Queries::Source
  # @rbs joins: Array[Skyward::ORM::Queries::Clauses::Join]
  # @rbs outer: Skyward::ORM::Queries::Rendering?
  # @rbs return: void
  def initialize(adapter, source, joins, outer: nil)
    @adapter = adapter
    @source = source
    @joins = joins
    @outer = outer
    @placeholders = 0
  end

  # @rbs return: String
  def placeholder
    outer = @outer
    outer ? outer.placeholder : @adapter.placeholder(@placeholders += 1)
  end

  # @rbs return: String?
  def unlimited = @adapter.unlimited

  # @rbs index: Integer
  # @rbs return: String
  def bind(index)
    outer = @outer
    return outer.bind(index) if outer

    @placeholders = [@placeholders, index].max
    @adapter.placeholder(index)
  end

  # @rbs name: Symbol
  # @rbs table: Skyward::ORM::Queries::table
  # @rbs return: String
  def qualified(name, table = @source.table)
    return Skyward::ORM::Statements.quote(name) if @joins.empty?

    prefixed(Skyward::ORM::Statements.sql_name(table, @source.alias_name), name)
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
    when Skyward::ORM::Queries::Terms::Scalar then scalar(term.plan)
    else "(#{condition(term)})"
    end
  end

  # @rbs order: Skyward::ORM::Queries::Terms::Ordering
  # @rbs return: String
  def ordered(order)
    term = Skyward::ORM::Queries::Terms.decimal(order.term, [])
    "#{operand(term)} #{order.direction.upcase}"
  end

  # @rbs conditions: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs return: String?
  def where(conditions) = ("WHERE #{conjunction(conditions)}" unless conditions.empty?)

  # @rbs return: Array[String]
  def joins
    @joins.map do |join|
      clause = "#{join.keyword} #{relation(join.source)}"
      [clause, ("ON #{conjunction(join.conditions)}" unless join.conditions.empty?)].compact.join(' ')
    end
  end

  # @rbs conditions: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs return: String?
  def having(conditions) = ("HAVING #{conjunction(conditions)}" unless conditions.empty?)

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: String
  def from(plan)
    [
      "FROM #{relation(plan.source)}",
      *joins,
      where(plan.conditions),
      ("GROUP BY #{plan.groups.map { |term| operand(term) }.join(', ')}" unless plan.groups.empty?),
      having(plan.having),
      ("ORDER BY #{plan.orders.map { |order| ordered(order) }.join(', ')}" unless plan.orders.empty?),
      (plan.limit ? "LIMIT #{row_count_placeholder(plan.limit)}" : (unlimited if plan.offset)),
      ("OFFSET #{row_count_placeholder(plan.offset)}" if plan.offset)
    ].compact.join(' ')
  end

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs collated: bool
  # @rbs return: String
  def select(plan, collated: false)
    "#{with(plan)}SELECT #{distinct(plan)}#{columns(plan, collated)} #{from(plan)}"
  end

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: String
  def probe(plan)
    return select(plan) if plan.distinct

    "#{with(plan)}SELECT #{plan.groups.empty? && !plan.having.empty? ? 'COUNT(*)' : '1'} #{from(plan)}"
  end

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: String
  def count(plan)
    whole = !plan.distinct && plan.groups.empty? && plan.having.empty? && plan.limit.nil? && plan.offset.nil?
    return "#{with(plan)}SELECT COUNT(*) #{from(plan)}" if whole

    %(SELECT COUNT(*) FROM (#{probe(plan)}) AS "counted")
  end

  protected

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: String
  def scalar_select(plan) = "#{with(plan)}SELECT #{distinct(plan)}#{selected(plan)} #{from(plan)}"

  # @rbs table: Skyward::ORM::Queries::table
  # @rbs alias_name: Symbol?
  # @rbs return: :left_joined | :present | nil
  def join_kind(table, alias_name)
    refs.fetch([table.table_name, alias_name]) { @outer&.join_kind(table, alias_name) }
  end

  private

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: String?
  def with(plan)
    return if plan.ctes.empty?

    written = plan.ctes.map do |name, cte|
      "#{Skyward::ORM::Statements.quote(name)} AS (#{nested(cte).select(cte, collated: true)})"
    end
    "WITH #{written.join(', ')} "
  end

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: String?
  def distinct(plan) = ('DISTINCT ' if plan.distinct)

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs collated: bool
  # @rbs return: String
  def columns(plan, collated)
    Skyward::ORM::Tables::Columns.of(plan.row).map do |column|
      term = plan.expressions.fetch(column.name, nil)
      term ? named(column, term, collated) : qualified(column.name)
    end.join(', ')
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs term: Skyward::ORM::Queries::Terms::term
  # @rbs collated: bool
  # @rbs return: String
  def named(column, term, collated)
    sql = operand(term)
    sql = @adapter.collate_decimal(sql) if collated && column.type == :decimal
    "#{sql} AS #{Skyward::ORM::Statements.quote(column.name)}"
  end

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: String
  def selected(plan)
    member, term = Skyward::ORM::Queries::Terms.selection(plan)
    term ? operand(term) : qualified(member)
  end

  # @rbs source: Skyward::ORM::Queries::Source
  # @rbs return: String
  def relation(source)
    definition = source.definition
    return Skyward::ORM::Statements.aliased(source.table, source.alias_name) unless definition

    "(#{nested(definition).select(definition, collated: true)}) AS " \
      "#{Skyward::ORM::Statements.quote(source.table.table_name)}"
  end

  # @rbs given: Integer | Symbol | Skyward::ORM::Queries::Terms::Bound | nil
  # @rbs return: String
  def row_count_placeholder(given) = given.is_a?(Skyward::ORM::Queries::Terms::Bound) ? bind(given.index) : placeholder

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: Skyward::ORM::Queries::Rendering
  def nested(plan)
    Skyward::ORM::Queries::Rendering.new(@adapter, plan.source, plan.joins, outer: self)
  end

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: String
  def scalar(plan) = "(#{nested(plan).scalar_select(plan)})"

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
    when Skyward::ORM::Queries::Terms::Exists then "EXISTS (#{nested(term.plan).probe(term.plan)})"
    when Skyward::ORM::Queries::Terms::Truth then "(#{condition(term.term)}) IS TRUE"
    when Skyward::ORM::Queries::Terms::Negation then negation(term.conditions)
    when Skyward::ORM::Queries::Terms::Conjunction then conjunction(term.conditions)
    when Skyward::ORM::Queries::Terms::Disjunction
      "#{alternative(term.left)} OR #{alternative(term.right)}"
    else operand(term)
    end
  end

  # @rbs reference: Symbol
  # @rbs name: Symbol
  # @rbs return: String
  def prefixed(reference, name)
    "#{Skyward::ORM::Statements.quote(reference)}.#{Skyward::ORM::Statements.quote(name)}"
  end

  # @rbs term: Skyward::ORM::Queries::Terms::Column
  # @rbs return: String
  def column(term)
    return qualified(term.name, term.table) unless term.qualified

    if join_kind(term.table, term.alias_name).nil?
      raise ArgumentError,
            "#{@source.table} can't use #{term.table}.#{term.name}, since the query doesn't join " \
            "#{Skyward::ORM::Statements.described(term.table, term.alias_name)}"
    end

    prefixed(Skyward::ORM::Statements.sql_name(term.table, term.alias_name), term.name)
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
    when Skyward::ORM::Queries::Terms::Fragment, Skyward::ORM::Queries::Terms::Null,
         Skyward::ORM::Queries::Terms::Exists then true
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
    column.nullable || column.type == :untyped || join_kind(term.table, term.alias_name) == :left_joined
  end

  # @rbs return: Hash[[Symbol, Symbol?], :left_joined | :present]
  def refs
    {
      [@source.table.table_name, @source.alias_name] => :present,
      **@joins.to_h do |join|
        [[join.source.table.table_name, join.source.alias_name], join.keyword == 'LEFT JOIN' ? :left_joined : :present]
      end
    }
  end
end
