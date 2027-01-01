# frozen_string_literal: true

module Skyward::ORM::Queries::Terms
  extend self

  # @rbs!
  #   type direction = :asc | :desc
  #   type term = :bound | Raw | Value | Column | Decimal | Fragment | Comparison | Null | InList |
  #               Truth | Negation | Conjunction | Disjunction

  Raw = Data.define(
    :sql #: String
  )

  Value = Data.define(
    :column, #: Skyward::ORM::Tables::Column
    :value #: untyped
  )

  Column = Data.define(
    :table, #: singleton(Skyward::ORM::Record)
    :name, #: Symbol
    :qualified #: bool
  )

  Decimal = Data.define(
    :term #: term
  )

  Fragment = Data.define(
    :sql, #: String
    :terms #: Array[term]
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

  UNTYPED = Skyward::ORM::Tables::Column.new(
    name: :expression, type: :untyped, nullable: true, union: [], element: nil
  ) #: Skyward::ORM::Tables::Column

  DECIMAL = UNTYPED.with(type: :decimal) #: Skyward::ORM::Tables::Column

  # @rbs sql: String
  # @rbs values: Array[untyped]
  # @rbs return: Fragment
  def fragment(sql, values)
    scalars = values.map { |value| value.is_a?(Skyward::ORM::Expression) ? nil : value }
    Skyward::ORM::Statements::Placeholders.require_scalars(scalars, 'An SQL condition')
    terms = values.map do |value|
      value.is_a?(Skyward::ORM::Expression) ? value.term : Value.new(column: UNTYPED, value:)
    end
    Fragment.new(sql:, terms:)
  end

  # @rbs term: term
  # @rbs operator: String
  # @rbs value: untyped
  # @rbs return: Comparison
  def compare(term, operator, value)
    case value
    when Skyward::ORM::Expression then Comparison.new(left: term, operator:, right: value.term)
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
    return [compare(term, '=', value)] if value.is_a?(Skyward::ORM::Expression)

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
    else [comparison(term, '=', value)]
    end
  end

  # @rbs term: term
  # @rbs return: Array[term]
  def conditions(term)
    return term.conditions if term.is_a?(Conjunction)

    if term.is_a?(Column) && !%i[boolean untyped].include?(column(term).type)
      raise ArgumentError, "#{subject(term)} isn't a condition. Compare it with a value, such as with eq"
    end

    [term]
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs terms: Array[term]
  # @rbs return: [Array[term], Array[untyped]]
  def shapes(adapter, terms)
    return [terms, []] if terms.empty?

    pairs = terms.map { |term| shape(adapter, term) }
    [pairs.map { |shape, _| shape }, pairs.flat_map { |_, binds| binds }]
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs term: term
  # @rbs return: [term, Array[untyped]]
  def shape(adapter, term)
    case term
    when Value then [:bound, [Skyward::ORM::Statements.encode(adapter, term.column, term.value)]]
    when Comparison
      left, left_binds = shape(adapter, term.left)
      right, right_binds = shape(adapter, term.right)
      [term.with(left:, right:), left_binds + right_binds]
    when InList then listed(adapter, term)
    when Fragment
      terms, binds = shapes(adapter, term.terms)
      [term.with(terms:), binds]
    when Decimal, Null
      inner, binds = shape(adapter, term.term)
      [term.with(term: inner), binds]
    when Negation, Conjunction
      conditions, binds = shapes(adapter, term.conditions)
      [term.with(conditions:), binds]
    when Disjunction
      left, left_binds = shapes(adapter, term.left)
      right, right_binds = shapes(adapter, term.right)
      [term.with(left:, right:), left_binds + right_binds]
    else [term, []]
    end
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs orders: Array[Ordering]
  # @rbs return: [Array[Ordering], Array[untyped]]
  def order_shapes(adapter, orders)
    return [orders, []] if orders.all? { |order| order.term.is_a?(Column) }

    terms, binds = shapes(adapter, orders.map(&:term))
    [orders.map.with_index { |order, index| order.with(term: terms.fetch(index)) }, binds]
  end

  # @rbs term: Column
  # @rbs return: Skyward::ORM::Tables::Column
  def column(term) = term.table.schema.columns.fetch(term.name)

  # @rbs tables: Array[singleton(Skyward::ORM::Record)]
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs return: bool
  def among?(tables, table) = tables.any? { |candidate| candidate.table_name == table.table_name }

  # @rbs term: term
  # @rbs return: Array[Column]
  def column_terms(term)
    case term
    when Column then [term]
    when Decimal, Null, InList then column_terms(term.term)
    when Comparison then column_terms(term.left) + column_terms(term.right)
    when Fragment then term.terms.flat_map { |inner| column_terms(inner) }
    when Negation, Conjunction then term.conditions.flat_map { |inner| column_terms(inner) }
    when Disjunction then (term.left + term.right).flat_map { |inner| column_terms(inner) }
    else []
    end
  end

  private

  # @rbs term: term
  # @rbs return: Skyward::ORM::Tables::Column
  def typed(term)
    case term
    when Column then column(term)
    when Decimal then DECIMAL
    else UNTYPED
    end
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

  # @rbs term: term
  # @rbs values: Array[untyped]
  # @rbs return: term
  def decimal(term, values)
    return term if term.is_a?(Column) || values.none?(BigDecimal)

    Decimal.new(term:)
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs term: InList
  # @rbs return: [InList, Array[untyped]]
  def listed(adapter, term)
    inner, binds = shape(adapter, term.term)
    column = typed(term.term)
    items = term.values.map { |value| Skyward::ORM::Statements.encode(adapter, column, value) }
    [
      term.with(term: inner, values: items.map { :bound }),
      [*(binds unless items.empty?), *items, *(binds if term.null)]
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
