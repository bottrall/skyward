# frozen_string_literal: true

module Skyward::ORM::Queries::Terms
  extend self

  # @rbs!
  #   type direction = :asc | :desc
  #   type term = :bound | Raw | Bound | Value | Column | Decimal | Fragment | Aggregate | Comparison | Null | InList |
  #               Truth | Negation | Conjunction | Disjunction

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
    # @rbs return: void
    def initialize(adapter, grouped:)
      @adapter = adapter
      @values = []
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

    nonboolean = term.is_a?(Column) && !%i[boolean untyped].include?(column(term).type)
    if term.is_a?(Aggregate) || nonboolean
      raise ArgumentError, "#{subject(term)} isn't a condition. Compare it with a value, such as with eq"
    end

    [term]
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs terms: Array[term]
  # @rbs bindings: Bindings?
  # @rbs return: [Array[term], Array[untyped]]
  def shapes(adapter, terms, bindings: nil)
    return [terms, []] if terms.empty?

    pairs = terms.map { |term| shape(adapter, term, bindings:) }
    [pairs.map { |shape, _| shape }, pairs.flat_map { |_, binds| binds }]
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs term: term
  # @rbs bindings: Bindings?
  # @rbs return: [term, Array[untyped]]
  def shape(adapter, term, bindings: nil)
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
               left, left_binds = shape(adapter, term.left, bindings:)
               right, right_binds = shape(adapter, term.right, bindings:)
               [term.with(left:, right:), left_binds + right_binds]
             when InList then listed(adapter, term, bindings:)
             when Fragment
               terms, binds = shapes(adapter, term.terms, bindings:)
               [term.with(terms:), binds]
             when Decimal, Null, Aggregate
               inner, binds = shape(adapter, term.term, bindings:)
               [term.with(term: inner), binds]
             when Negation, Conjunction
               conditions, binds = shapes(adapter, term.conditions, bindings:)
               [term.with(conditions:), binds]
             when Disjunction
               left, left_binds = shapes(adapter, term.left, bindings:)
               right, right_binds = shapes(adapter, term.right, bindings:)
               [term.with(left:, right:), left_binds + right_binds]
             else [term, []]
             end #: [term, Array[untyped]]
    bindings&.share(term, result.fetch(0))
    result
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs orders: Array[Ordering]
  # @rbs bindings: Bindings?
  # @rbs return: [Array[Ordering], Array[untyped]]
  def order_shapes(adapter, orders, bindings: nil)
    return [orders, []] if orders.all? { |order| order.term.is_a?(Column) }

    terms, binds = shapes(adapter, orders.map(&:term), bindings:)
    [orders.map.with_index { |order, index| order.with(term: terms.fetch(index)) }, binds]
  end

  # @rbs term: Column
  # @rbs return: Skyward::ORM::Tables::Column
  def column(term) = term.table.schema.columns.fetch(term.name)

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

  # @rbs tables: Array[singleton(Skyward::ORM::Record)]
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs return: bool
  def among?(tables, table) = tables.any? { |candidate| candidate.table_name == table.table_name }

  # @rbs term: term
  # @rbs return: Array[Column]
  def column_terms(term)
    case term
    when Column then [term]
    when Decimal, Null, InList, Aggregate then column_terms(term.term)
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
    return column(term) if term.is_a?(Column)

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

  # @rbs term: term
  # @rbs values: Array[untyped]
  # @rbs return: term
  def decimal(term, values)
    return term if term.is_a?(Column) || decimal?(term) || values.none?(BigDecimal)

    Decimal.new(term:)
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs term: InList
  # @rbs bindings: Bindings?
  # @rbs return: [InList, Array[untyped]]
  def listed(adapter, term, bindings:)
    column = typed(term.term)
    inner_bindings = bindings unless term.values.empty? && !term.null
    inner, binds = shape(adapter, term.term, bindings: inner_bindings)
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
