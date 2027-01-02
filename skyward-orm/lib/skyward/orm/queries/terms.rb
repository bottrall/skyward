# frozen_string_literal: true

module Skyward::ORM::Queries::Terms
  extend self

  # @rbs!
  #   type direction = :asc | :desc
  #   type term = :bound | Raw | Bound | Value | Column | Decimal | Fragment | Aggregate | Comparison | Null | InList |
  #               Truth | Negation | Conjunction | Disjunction | Scalar | Exists

  Raw = Data.define(
    :sql #: String
  )

  Bound = Data.define(
    :index #: Integer
  )

  Value = Data.define(
    :column, #: Skyward::ORM::Tables::Column
    :value #: untyped
  )

  Column = Data.define(
    :table, #: Skyward::ORM::Queries::table
    :name, #: Symbol
    :qualified, #: bool
    :alias_name #: Symbol?
  )

  Decimal = Data.define(
    :term #: term
  )

  Fragment = Data.define(
    :sql, #: String
    :terms #: Array[term]
  )

  Aggregate = Data.define(
    :function, #: Symbol
    :term #: term
  )

  Comparison = Data.define(
    :left, #: term
    :operator, #: String
    :right #: term
  )

  Null = Data.define(
    :term #: term
  )

  InList = Data.define(
    :term, #: term
    :values, #: Array[untyped]
    :null #: bool
  )

  Truth = Data.define(
    :term #: term
  )

  Negation = Data.define(
    :conditions #: Array[term]
  )

  Conjunction = Data.define(
    :conditions #: Array[term]
  )

  Disjunction = Data.define(
    :left, #: Array[term]
    :right #: Array[term]
  )

  Ordering = Data.define(
    :term, #: term
    :direction #: direction
  )

  Scalar = Data.define(
    :plan #: Skyward::ORM::Queries::Plan
  )

  Exists = Data.define(
    :plan #: Skyward::ORM::Queries::Plan
  )

  UNTYPED = Skyward::ORM::Tables::Column.new(
    name: :expression, type: :untyped, nullable: true, union: [], element: nil
  ) #: Skyward::ORM::Tables::Column

  DECIMAL = UNTYPED.with(type: :decimal) #: Skyward::ORM::Tables::Column

  class Bindings
    # @rbs @adapter: Skyward::ORM::_Adapter
    # @rbs @values: Array[untyped]
    # @rbs @grouped: Array[term]
    # @rbs @shaped: Hash[term, term]

    # @rbs adapter: Skyward::ORM::_Adapter
    # @rbs grouped: Array[term]
    # @rbs values: Array[untyped]
    # @rbs return: void
    def initialize(adapter, grouped:, values: [])
      @adapter = adapter
      @values = values.dup
      @grouped = grouped
      @shaped = {}
    end

    # @rbs value: Value
    # @rbs return: Bound
    def slot(value)
      index = @values.push(Skyward::ORM::Statements.encode(@adapter, value.column, value.value)).size
      Bound.new(index:)
    end

    # @rbs return: Array[untyped]
    def values = @values.dup

    # @rbs term: term
    # @rbs return: term?
    def shared(term) = @shaped.fetch(term, nil)

    # @rbs term: term
    # @rbs shaped: term
    # @rbs return: void
    def share(term, shaped)
      @shaped[term] = shaped if @grouped.include?(term)
    end
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs values: Array[untyped]
  # @rbs &: () -> Array[term]
  # @rbs return: Bindings?
  def bindings(adapter, values: [])
    return unless adapter.numbered_placeholders?

    grouped = yield
    Bindings.new(adapter, grouped:, values:) unless grouped.empty?
  end

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: Array[term]
  def plan_terms(plan)
    plan.expressions.values + plan.joins.flat_map(&:conditions) + plan.conditions + plan.groups + plan.having +
      plan.orders.map(&:term)
  end

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: Array[term]
  def grouped(plan)
    ordered = plan.distinct ? plan.orders.map(&:term) : [] #: Array[term]
    plan.groups + ordered + nested_groups(plan_terms(plan)) + subplans(plan).flat_map { |inner| grouped(inner) }
  end

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: Array[singleton(Skyward::ORM::Record)]
  def tables(plan)
    read = [plan.source, *plan.joins.map(&:source)].map(&:table).grep(Class) #: Array[singleton(Skyward::ORM::Record)]
    subplans(plan).flat_map { |inner| tables(inner) } + read
  end

  # @rbs terms: Array[term]
  # @rbs return: Array[term]
  def nested_groups(terms)
    terms.flat_map do |term|
      case term
      when Scalar, Exists then grouped(term.plan)
      else nested_groups(children(term))
      end
    end
  end

  # @rbs value: untyped
  # @rbs return: bool
  def expression?(value) = value.is_a?(Skyward::ORM::Expression) || value.is_a?(Skyward::ORM::Queries::Clauses)

  # @rbs sql: String
  # @rbs values: Array[untyped]
  # @rbs return: Fragment
  def fragment(sql, values)
    scalars = values.map { |value| expression?(value) ? nil : value }
    Skyward::ORM::Statements::Placeholders.require_scalars(scalars, 'An SQL condition')
    terms = values.map do |value|
      expression?(value) ? value.term : Value.new(column: UNTYPED, value:)
    end
    Fragment.new(sql:, terms:)
  end

  # @rbs term: term
  # @rbs operator: String
  # @rbs value: untyped
  # @rbs return: Comparison
  def compare(term, operator, value)
    case value
    when Skyward::ORM::Expression, Skyward::ORM::Queries::Clauses
      Comparison.new(left: decimal(term, []), operator:, right: decimal(value.term, []))
    when nil, Array, Range
      raise ArgumentError,
            "#{subject(term)} can't be compared with #{value.inspect}, only with one value. " \
            'Match nil, an Array or a range with eq'
    else
      require_comparable(term, value)
      comparison(decimal(term, [value]), operator, value)
    end
  end

  # @rbs term: term
  # @rbs value: untyped
  # @rbs return: Array[term]
  def equal(term, value)
    return [compare(term, '=', value)] if expression?(value)

    present = value.is_a?(Array) ? value.compact : value
    require_comparable(term, present) unless present.nil?
    match(decimal(term, Skyward::ORM::Tables::Values.candidates(present)), value)
  end

  # @rbs term: term
  # @rbs value: untyped
  # @rbs return: Array[term]
  def match(term, value)
    case value
    when nil then [Null.new(term:)]
    when Array then [InList.new(term:, values: value.compact, null: value.include?(nil))]
    when Range then within(term, value)
    when Skyward::ORM::Queries::Clauses
      [Comparison.new(left: decimal(term, []), operator: 'IN', right: value.term)]
    else [comparison(term, '=', value)]
    end
  end

  # @rbs function: Symbol
  # @rbs term: term
  # @rbs return: Aggregate
  def aggregate(function, term)
    if term.is_a?(Aggregate)
      raise ArgumentError, "An aggregate can't contain another aggregate, so it can't #{function} it"
    end
    if function == :sum && term.is_a?(Column) &&
       !Skyward::Core::Types::Fields::NUMBERS.include?(column(term).type)
      raise ArgumentError, "#{subject(term)} is #{column(term).type}, which sum can't add"
    end

    Aggregate.new(function:, term:)
  end

  # @rbs term: term
  # @rbs return: Array[term]
  def conditions(term)
    return term.conditions if term.is_a?(Conjunction)

    nonboolean = (term.is_a?(Column) || term.is_a?(Scalar)) && !%i[boolean untyped].include?(typed(term).type)
    if term.is_a?(Aggregate) || nonboolean
      raise ArgumentError, "#{subject(term)} isn't a condition. Compare it with a value, such as with eq"
    end

    [term]
  end

  # @rbs term: term
  # @rbs values: Array[untyped]
  # @rbs return: term
  def decimal(term, values)
    return term if term.is_a?(Column) || decimal?(term)
    return term unless values.any?(BigDecimal) || (term.is_a?(Scalar) && scalar_column(term.plan).type == :decimal)

    Decimal.new(term:)
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs terms: Array[term]
  # @rbs bindings: Bindings?
  # @rbs declared: Hash[Symbol, Skyward::ORM::Queries::Plan?]
  # @rbs return: [Array[term], Array[untyped]]
  def shapes(adapter, terms, bindings: nil, declared: {})
    return [terms, []] if terms.empty?

    pairs = terms.map { |term| shape(adapter, term, bindings:, declared:) }
    [pairs.map { |shape, _| shape }, pairs.flat_map { |_, binds| binds }]
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs term: term
  # @rbs bindings: Bindings?
  # @rbs declared: Hash[Symbol, Skyward::ORM::Queries::Plan?]
  # @rbs return: [term, Array[untyped]]
  def shape(adapter, term, bindings: nil, declared: {})
    if bindings
      found = bindings.shared(term)
      return [found, []] if found
    end

    result = case term
             when Value
               if bindings then [bindings.slot(term), []]
               else [:bound, [Skyward::ORM::Statements.encode(adapter, term.column, term.value)]]
               end
             when Comparison
               left, left_binds = shape(adapter, term.left, bindings:, declared:)
               right, right_binds = shape(adapter, term.right, bindings:, declared:)
               [term.with(left:, right:), left_binds + right_binds]
             when InList then listed(adapter, term, bindings:, declared:)
             when Fragment
               terms, binds = shapes(adapter, term.terms, bindings:, declared:)
               [term.with(terms:), binds]
             when Decimal, Null, Aggregate
               inner, binds = shape(adapter, term.term, bindings:, declared:)
               [term.with(term: inner), binds]
             when Negation, Conjunction
               conditions, binds = shapes(adapter, term.conditions, bindings:, declared:)
               [term.with(conditions:), binds]
             when Disjunction
               left, left_binds = shapes(adapter, term.left, bindings:, declared:)
               right, right_binds = shapes(adapter, term.right, bindings:, declared:)
               [term.with(left:, right:), left_binds + right_binds]
             when Scalar, Exists
               plan, binds = shape_plan(adapter, term.plan, bindings:, declared:)
               [term.with(plan:), binds]
             else [term, []]
             end #: [term, Array[untyped]]
    bindings&.share(term, result.fetch(0))
    result
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs orders: Array[Ordering]
  # @rbs bindings: Bindings?
  # @rbs declared: Hash[Symbol, Skyward::ORM::Queries::Plan?]
  # @rbs return: [Array[Ordering], Array[untyped]]
  def order_shapes(adapter, orders, bindings: nil, declared: {})
    return [orders, []] if orders.all? { |order| order.term.is_a?(Column) }

    terms, binds = shapes(adapter, orders.map(&:term), bindings:, declared:)
    [orders.map.with_index { |order, index| order.with(term: terms.fetch(index)) }, binds]
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs bindings: Bindings?
  # @rbs declared: Hash[Symbol, Skyward::ORM::Queries::Plan?]
  # @rbs return: [Skyward::ORM::Queries::Plan, Array[untyped]]
  def shape_plan(adapter, plan, bindings: nil, declared: {})
    ctes, cte_binds, declared = shape_ctes(adapter, plan.ctes, bindings:, declared:)
    expressions, expression_binds = shapes(adapter, plan.expressions.values, bindings:, declared:)
    source, source_binds = shape_source(adapter, plan.source, bindings:, declared:)
    joins, join_binds = shape_joins(adapter, plan.joins, bindings:, declared:)
    conditions, condition_binds = shapes(adapter, plan.conditions, bindings:, declared:)
    groups, group_binds = shapes(adapter, plan.groups, bindings:, declared:)
    having, having_binds = shapes(adapter, plan.having, bindings:, declared:)
    orders, order_binds = order_shapes(adapter, plan.orders, bindings:, declared:)
    limit, limit_binds = shape_count(plan.limit, bindings:)
    offset, offset_binds = shape_count(plan.offset, bindings:)
    shaped = plan.with(
      ctes:,
      expressions: plan.expressions.keys.zip(expressions).to_h,
      source:,
      joins:,
      conditions:,
      groups:,
      having:,
      orders:,
      limit:,
      offset:
    )
    binds = [
      cte_binds, expression_binds, source_binds, join_binds, condition_binds, group_binds, having_binds,
      order_binds, limit_binds, offset_binds
    ].flatten(1)
    [shaped, binds]
  end

  # @rbs term: Column
  # @rbs return: Skyward::ORM::Tables::Column
  def column(term) = term.table.schema.columns.fetch(term.name)

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: [Symbol, term?]
  def selection(plan)
    member = Skyward::ORM::Tables::Columns.names(plan.row).fetch(0)
    [member, plan.expressions.fetch(member, nil)]
  end

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: void
  def require_one_column(plan)
    members = Skyward::ORM::Tables::Columns.names(plan.row)
    return if members.one?

    raise ArgumentError,
          "#{plan.source.table} can't be a value, since it selects #{members.size} columns, not one. " \
          'Select one column with select'
  end

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: Skyward::ORM::Tables::Column
  def scalar_column(plan)
    member, term = selection(plan)
    selected = term ? typed(term) : plan.source.table.schema.columns.fetch(member)
    selected.with(nullable: true)
  end

  # @rbs term: term
  # @rbs return: bool
  def decimal?(term)
    case term
    when Column then column(term).type == :decimal
    when Decimal then true
    when Aggregate then %i[sum min max].include?(term.function) && decimal?(term.term)
    else false
    end
  end

  # @rbs term: term
  # @rbs return: Array[Column]
  def column_terms(term)
    case term
    when Column then [term]
    when Scalar, Exists then outer_columns(term.plan)
    else children(term).flat_map { |child| column_terms(child) }
    end
  end

  private

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: Array[Skyward::ORM::Queries::Plan]
  def subplans(plan)
    plan.ctes.map { |_, cte| cte } + [plan.source, *plan.joins.map(&:source)].filter_map(&:definition)
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs ctes: Array[[Symbol, Skyward::ORM::Queries::Plan]]
  # @rbs bindings: Bindings?
  # @rbs declared: Hash[Symbol, Skyward::ORM::Queries::Plan?]
  # @rbs return: [Array[[Symbol, Skyward::ORM::Queries::Plan]], Array[untyped], Hash[Symbol, Skyward::ORM::Queries::Plan?]]
  def shape_ctes(adapter, ctes, bindings:, declared:)
    unread = ctes.to_h { |name, _| [name, nil] } #: Hash[Symbol, Skyward::ORM::Queries::Plan?]
    pairs = ctes.map.with_index do |(name, cte), index|
      readable = declared.merge(unread, ctes.first(index + 1).to_h)
      inner, binds = shape_plan(adapter, cte, bindings:, declared: readable)
      [[name, inner], binds]
    end #: Array[[[Symbol, Skyward::ORM::Queries::Plan], Array[untyped]]]
    [pairs.map { |cte, _| cte }, pairs.flat_map { |_, binds| binds }, declared.merge(ctes.to_h)]
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs source: Skyward::ORM::Queries::Source
  # @rbs bindings: Bindings?
  # @rbs declared: Hash[Symbol, Skyward::ORM::Queries::Plan?]
  # @rbs return: [Skyward::ORM::Queries::Source, Array[untyped]]
  def shape_source(adapter, source, bindings:, declared:)
    name = source.table.table_name
    definition = source.definition
    named = declared.fetch(name, nil)
    return [source.with(definition: nil), []] if named && named == definition

    if named || (declared.key?(name) && !definition)
      raise ArgumentError,
            "with names a query #{name.inspect}, but the query also reads something else by that name. " \
            'Rename one of them'
    end
    return [source, []] unless definition

    shaped, binds = shape_plan(adapter, definition, bindings:, declared:)
    [source.with(definition: shaped), binds]
  end

  # @rbs term: term
  # @rbs return: Array[term]
  def children(term)
    case term
    when Decimal, Null, InList, Aggregate, Truth then [term.term]
    when Comparison then [term.left, term.right]
    when Fragment then term.terms
    when Negation, Conjunction then term.conditions
    when Disjunction then term.left + term.right
    else []
    end
  end

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: Array[Column]
  def outer_columns(plan)
    own = Skyward::ORM::Statements.sql_names(plan.source.table, plan.source.alias_name, plan.joins)
    plan_terms(plan).flat_map { |term| column_terms(term) }.select do |column|
      column.qualified && !own.include?(Skyward::ORM::Statements.sql_name(column.table, column.alias_name))
    end
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs joins: Array[Skyward::ORM::Queries::Clauses::Join]
  # @rbs bindings: Bindings?
  # @rbs declared: Hash[Symbol, Skyward::ORM::Queries::Plan?]
  # @rbs return: [Array[Skyward::ORM::Queries::Clauses::Join], Array[untyped]]
  def shape_joins(adapter, joins, bindings:, declared:)
    pairs = joins.map do |join|
      source, source_binds = shape_source(adapter, join.source, bindings:, declared:)
      conditions, binds = shapes(adapter, join.conditions, bindings:, declared:)
      [join.with(source:, conditions:), source_binds + binds]
    end #: Array[[Skyward::ORM::Queries::Clauses::Join, Array[untyped]]]
    [pairs.map { |join, _| join }, pairs.flat_map { |_, binds| binds }]
  end

  # @rbs count: Integer | Symbol | Bound | nil
  # @rbs bindings: Bindings?
  # @rbs return: [Symbol | Bound | nil, Array[untyped]]
  def shape_count(count, bindings:)
    if count.nil? then [nil, []]
    elsif bindings then [bindings.slot(Value.new(column: UNTYPED, value: count)), []]
    else [:bound, [count]]
    end
  end

  # @rbs term: term
  # @rbs return: Skyward::ORM::Tables::Column
  def typed(term)
    return column(term) if term.is_a?(Column)
    return scalar_column(term.plan) if term.is_a?(Scalar)

    decimal?(term) ? DECIMAL : UNTYPED
  end

  # @rbs term: term
  # @rbs operator: String
  # @rbs value: untyped
  # @rbs return: Comparison
  def comparison(term, operator, value)
    Comparison.new(left: term, operator:, right: Value.new(column: typed(term), value:))
  end

  # @rbs term: term
  # @rbs range: Range[untyped]
  # @rbs return: Array[term]
  def within(term, range)
    ends = [
      (comparison(term, '>=', range.begin) unless range.begin.nil?),
      (comparison(term, range.exclude_end? ? '<' : '<=', range.end) unless range.end.nil?)
    ].compact
    raise ArgumentError, "#{subject(term)} can't match #{range.inspect}, a range with neither end" if ends.empty?

    ends
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs term: InList
  # @rbs bindings: Bindings?
  # @rbs declared: Hash[Symbol, Skyward::ORM::Queries::Plan?]
  # @rbs return: [InList, Array[untyped]]
  def listed(adapter, term, bindings:, declared:)
    column = typed(term.term)
    inner_bindings = bindings unless term.values.empty? && !term.null
    inner, binds = shape(adapter, term.term, bindings: inner_bindings, declared:)
    items, item_binds = shapes(adapter, term.values.map { |value| Value.new(column:, value:) }, bindings:)
    [
      term.with(term: inner, values: items),
      [*(binds unless items.empty?), *item_binds, *(binds if term.null)]
    ]
  end

  # @rbs term: term
  # @rbs value: untyped
  # @rbs return: void
  def require_comparable(term, value)
    refused = if term.is_a?(Column)
                Skyward::ORM::Tables::Values.mismatch(term.table, column(term), value)
              else
                Skyward::ORM::Tables::Values.uncomparable(value)
              end
    raise ArgumentError, refused if refused
  end

  # @rbs term: term
  # @rbs return: String
  def subject(term) = term.is_a?(Column) ? "#{term.table}.#{term.name}" : 'An expression'
end
