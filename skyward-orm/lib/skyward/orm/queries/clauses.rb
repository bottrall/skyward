# frozen_string_literal: true

# @rbs generic R
module Skyward::ORM::Queries::Clauses
  DIRECTIONS = %i[asc desc].freeze #: Array[Skyward::ORM::Queries::Terms::direction]

  COUNT = Skyward::ORM::Tables::Column.new(
    name: :count, type: :integer, nullable: false, union: [], element: nil
  ) #: Skyward::ORM::Tables::Column

  Join = Data.define(
    :keyword, #: String
    :table, #: singleton(Skyward::ORM::Record)
    :conditions, #: Array[Skyward::ORM::Queries::Terms::term]
    :alias_name #: Symbol?
  )

  # @rbs @table: singleton(Skyward::ORM::Record)
  # @rbs @alias_name: Symbol?
  # @rbs @session: Skyward::ORM::Connection::Session
  # @rbs @joins: Array[Join]
  # @rbs @row: Class
  # @rbs @expressions: Hash[Symbol, Skyward::ORM::Queries::Terms::term]
  # @rbs @narrowed: bool
  # @rbs @conditions: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs @orders: Array[Skyward::ORM::Queries::Terms::Ordering]
  # @rbs @groups: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs @having: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs @limit: Integer?
  # @rbs @offset: Integer?

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs session: Skyward::ORM::Connection::Session
  # @rbs alias_name: Symbol?
  # @rbs joins: Array[Join]
  # @rbs row: Class
  # @rbs expressions: Hash[Symbol, Skyward::ORM::Queries::Terms::term]
  # @rbs narrowed: bool
  # @rbs conditions: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs orders: Array[Skyward::ORM::Queries::Terms::Ordering]
  # @rbs groups: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs having: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs limit: Integer?
  # @rbs offset: Integer?
  # @rbs return: void
  def initialize(
    table,
    session,
    alias_name: nil,
    joins: [],
    row: table,
    expressions: {},
    narrowed: false,
    conditions: [],
    orders: [],
    groups: [],
    having: [],
    limit: nil,
    offset: nil
  )
    @table = table
    @alias_name = alias_name
    @session = session
    @joins = [*joins].freeze
    @row = row
    @expressions = expressions.dup.freeze
    @narrowed = narrowed
    @conditions = [*conditions].freeze
    @orders = [*orders].freeze
    @groups = [*groups].freeze
    @having = [*having].freeze
    @limit = limit
    @offset = offset
    freeze
  end

  # @rbs table: singleton(Skyward::ORM::Record) | Skyward::ORM::Tables::Alias
  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **on: Symbol
  # @rbs return: self
  def join(table, condition = nil, *values, **on)
    joining('JOIN', table) { |join| join_conditions(join, condition, values, on) }
  end

  # @rbs table: singleton(Skyward::ORM::Record) | Skyward::ORM::Tables::Alias
  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **on: Symbol
  # @rbs return: self
  def left_join(table, condition = nil, *values, **on)
    joining('LEFT JOIN', table) { |join| join_conditions(join, condition, values, on) }
  end

  # @rbs table: singleton(Skyward::ORM::Record) | Skyward::ORM::Tables::Alias
  # @rbs return: self
  def cross_join(table) = joining('CROSS JOIN', table) { [] }

  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **conditions: untyped
  # @rbs return: self
  def where(condition = nil, *values, **conditions)
    with(narrowed: true, conditions: @conditions + build(condition, values, conditions))
  end

  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **conditions: untyped
  # @rbs return: self
  def exclude(condition = nil, *values, **conditions)
    built = build(condition, values, conditions)
    return with(narrowed: true) if built.empty?

    with(narrowed: true, conditions: [*@conditions, Skyward::ORM::Queries::Terms::Negation.new(conditions: built)])
  end

  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **conditions: untyped
  # @rbs return: self
  def or(condition = nil, *values, **conditions)
    raise ArgumentError, "#{@table} has no conditions to or with. Start with where or exclude." if @conditions.empty?

    built = build(condition, values, conditions)
    raise ArgumentError, "#{@table} has nothing to or with. Give or conditions or SQL." if built.empty?

    with(conditions: [Skyward::ORM::Queries::Terms::Disjunction.new(left: @conditions, right: built)])
  end

  # @rbs *columns: Symbol | Skyward::ORM::Expression[untyped] | Skyward::ORM::Queries::Terms::Ordering |
  #              Skyward::ORM::Queries::Clauses[untyped]
  # @rbs **directions: Skyward::ORM::Queries::Terms::direction
  # @rbs return: self
  def order(*columns, **directions)
    given = columns.map { |column| ordering(column) }
    Skyward::ORM::Statements.require_columns(@table, directions.keys)
    column, direction = directions.find { |_, candidate| !DIRECTIONS.include?(candidate) }
    raise ArgumentError, "#{@table} can't order #{column} by #{direction.inspect}, only :asc or :desc" if column

    directed = directions.map { |name, direction| Skyward::ORM::Queries::Terms::Ordering.new(term: own(name), direction:) }
    with(orders: @orders + given + directed)
  end

  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs *values: untyped
  # @rbs **conditions: untyped
  # @rbs return: self
  def having(condition = nil, *values, **conditions)
    with(having: @having + build(condition, values, conditions))
  end

  # @rbs *columns: Symbol | Skyward::ORM::Expression[untyped]
  # @rbs return: self
  def group(*columns)
    terms = columns.map do |column|
      case column
      when Symbol
        Skyward::ORM::Statements.require_columns(@table, [column])
        own(column)
      when Skyward::ORM::Expression then column.term
      else raise ArgumentError, "#{@table} can't group by #{column.inspect}, only columns or expressions"
      end
    end
    with(groups: @groups + terms)
  end

  # @rbs count: Integer
  # @rbs return: self
  def limit(count) = with(limit: require_count(:limit, count))

  # @rbs count: Integer
  # @rbs return: self
  def offset(count) = with(offset: require_count(:offset, count))

  # @rbs other: Skyward::ORM::Query[untyped]
  # @rbs return: self
  def merge(other)
    require_query(other)
    plan = other.plan
    unless plan.table == @table
      raise ArgumentError, "#{@table} can't merge a query of #{plan.table}, a different table class"
    end

    require_same_rows(plan)

    limit = plan.limit #: Integer?
    offset = plan.offset #: Integer?
    with(
      joins: merged_joins(plan.joins),
      narrowed: @narrowed || other.narrowed,
      conditions: @conditions + plan.conditions,
      orders: @orders + plan.orders,
      groups: @groups + plan.groups,
      having: @having + plan.having,
      limit: limit || @limit,
      offset: offset || @offset
    )
  end

  # @rbs [S] (Skyward::ORM::_Row[S] row, **String | Skyward::ORM::Expression[untyped] |
  #    Skyward::ORM::Queries::Clauses[untyped] expressions)
  #    -> Skyward::ORM::Projection[S]
  def select(row, **expressions)
    klass = row #: Class
    members = Skyward::ORM::Tables::Columns.names(klass)
    require_members(klass, members, expressions.keys)
    terms = expressions.slice(*members).transform_values do |given|
      case given
      when Skyward::ORM::Expression, Skyward::ORM::Queries::Clauses then given.term
      else Skyward::ORM::Queries::Terms::Raw.new(sql: given)
      end
    end
    with(query: Skyward::ORM::Projection, row: klass, expressions: terms)
  end

  # @rbs return: Skyward::ORM::Queries::Terms::term
  def term
    given = plan
    Skyward::ORM::Queries::Terms.require_one_column(given)
    Skyward::ORM::Queries::Terms::Scalar.new(plan: given)
  end

  # @rbs other: untyped
  # @rbs return: Skyward::ORM::Expression[bool]
  def lt(other) = expression.lt(other)

  # @rbs other: untyped
  # @rbs return: Skyward::ORM::Expression[bool]
  def lte(other) = expression.lte(other)

  # @rbs other: untyped
  # @rbs return: Skyward::ORM::Expression[bool]
  def gt(other) = expression.gt(other)

  # @rbs other: untyped
  # @rbs return: Skyward::ORM::Expression[bool]
  def gte(other) = expression.gte(other)

  # @rbs value: untyped
  # @rbs return: Skyward::ORM::Expression[bool]
  def eq(value) = expression.eq(value)

  # @rbs other: Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped]
  # @rbs return: Skyward::ORM::Expression[bool]
  def and(other) = expression.and(other)

  # @rbs return: Skyward::ORM::Expression[bool]
  def not = expression.not

  # @rbs return: Skyward::ORM::Queries::Terms::Ordering
  def desc = expression.desc

  # @rbs return: Array[Skyward::ORM::Queries::Terms::term]
  def conditions = expression.conditions

  # @rbs return: Skyward::ORM::Expression[bool]
  def exists
    Skyward::ORM::Expression.new(Skyward::ORM::Queries::Terms::Exists.new(plan: plan.with(expressions: {})))
  end

  # @rbs expressions: Hash[Symbol, Skyward::ORM::Queries::Terms::term]
  # @rbs orders: Array[Skyward::ORM::Queries::Terms::Ordering]
  # @rbs limit: Integer?
  # @rbs return: Skyward::ORM::Queries::Plan
  def plan(expressions: @expressions, orders: @orders, limit: @limit)
    Skyward::ORM::Queries::Plan.new(
      table: @table,
      alias_name: @alias_name,
      joins: @joins,
      row: @row,
      expressions:,
      conditions: @conditions,
      orders:,
      groups: @groups,
      having: @having,
      limit:,
      offset: @offset
    )
  end

  # @rbs return: Array[R]
  def run = rows(@orders, @limit)

  # @rbs return: R?
  def first = rows(@orders.empty? ? [ordering(@table.schema.primary_key)] : @orders, 1).first

  # @rbs **conditions: untyped
  # @rbs return: R?
  def find_by(**conditions) = where(**conditions).first

  # @rbs return: Integer
  def count
    database = @session.database
    prepare(database)
    sql, binds = selecting(database, :count, {}, [], @limit) do |rendering, shaped|
      counted = if @groups.empty? && @having.empty? && @limit.nil? && @offset.nil?
                  rendering.from(shaped)
                else
                  %(FROM (#{rendering.probe(shaped)}) AS "counted")
                end
      "SELECT COUNT(*) #{counted}"
    end
    database.adapter.decode(COUNT, database.execute(sql, binds).fetch(0).fetch(0))
  end

  # @rbs return: bool
  def exists?
    database = @session.database
    prepare(database)
    sql, binds = selecting(database, :exists, {}, [], [@limit, 1].compact.min) do |rendering, shaped|
      rendering.probe(shaped)
    end
    !database.execute(sql, binds).empty?
  end

  # @rbs return: [String, Array[untyped]]
  def to_sql = statement(@session.database, @orders, @limit)

  protected

  # @rbs return: bool
  def narrowed = @narrowed

  private

  # @rbs return: Skyward::ORM::Expression[untyped]
  def expression = Skyward::ORM::Expression.new(term)

  # @rbs query: singleton(Skyward::ORM::Query) | singleton(Skyward::ORM::Projection)
  # @rbs joins: Array[Join]
  # @rbs row: Class
  # @rbs expressions: Hash[Symbol, Skyward::ORM::Queries::Terms::term]
  # @rbs narrowed: bool
  # @rbs conditions: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs orders: Array[Skyward::ORM::Queries::Terms::Ordering]
  # @rbs groups: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs having: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs limit: Integer?
  # @rbs offset: Integer?
  # @rbs return: untyped
  def with(
    query: instance_of?(Skyward::ORM::Projection) ? Skyward::ORM::Projection : Skyward::ORM::Query,
    joins: @joins,
    row: @row,
    expressions: @expressions,
    narrowed: @narrowed,
    conditions: @conditions,
    orders: @orders,
    groups: @groups,
    having: @having,
    limit: @limit,
    offset: @offset
  )
    query.new(
      @table,
      @session,
      alias_name: @alias_name,
      joins:,
      row:,
      expressions:,
      narrowed:,
      conditions:,
      orders:,
      groups:,
      having:,
      limit:,
      offset:
    )
  end

  # @rbs keyword: String
  # @rbs table: singleton(Skyward::ORM::Record) | Skyward::ORM::Tables::Alias
  # @rbs &: (Join join) -> Array[Skyward::ORM::Queries::Terms::term]
  # @rbs return: untyped
  def joining(keyword, table)
    klass, alias_name = joinable(table)
    join = Join.new(keyword:, table: klass, conditions: [], alias_name:)
    with(joins: [*@joins, join.with(conditions: yield(join))])
  end

  # @rbs table: singleton(Skyward::ORM::Record) | Skyward::ORM::Tables::Alias
  # @rbs return: [singleton(Skyward::ORM::Record), Symbol?]
  def joinable(table)
    klass, alias_name = table.is_a?(Skyward::ORM::Tables::Alias) ? [table.table, table.name] : [table, nil]
    unless klass.is_a?(Class) && klass < Skyward::ORM::Record && klass.schema.table
      raise ArgumentError, "#{@table} can't join #{table.inspect}, which isn't a table class"
    end

    name = Skyward::ORM::Statements.sql_name(klass, alias_name)
    if names.include?(name)
      raise ArgumentError, "#{@table} can't join #{table.inspect}, since #{name} is already in the query"
    end

    [klass, alias_name]
  end

  # @rbs join: Join
  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs values: Array[untyped]
  # @rbs on: Hash[Symbol, Symbol]
  # @rbs return: Array[Skyward::ORM::Queries::Terms::term]
  def join_conditions(join, condition, values, on)
    label = Skyward::ORM::Statements.described(join.table, join.alias_name)
    if !on.empty? && !condition.nil?
      raise ArgumentError, "#{@table} can't join #{label} on both columns and a condition. Give one or the other"
    end
    return column_conditions(join, on) unless on.empty?

    built = given(condition, values)
    if built.empty?
      raise ArgumentError,
            "#{@table} can't join #{label} on nothing. Give it columns, such as list_id: :id, or a condition"
    end
    require_joined_tables(join, built)
    built
  end

  # @rbs join: Join
  # @rbs on: Hash[Symbol, Symbol]
  # @rbs return: Array[Skyward::ORM::Queries::Terms::term]
  def column_conditions(join, on)
    on.sort.flat_map do |column, joined|
      own_column = Skyward::ORM::Statements.column_expression(@table, column, @alias_name)
      own_column.eq(Skyward::ORM::Statements.column_expression(join.table, joined, join.alias_name)).conditions
    end
  end

  # @rbs join: Join
  # @rbs conditions: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs return: void
  def require_joined_tables(join, conditions)
    allowed = [*names, Skyward::ORM::Statements.join_name(join)]
    stranger = conditions.flat_map { |term| Skyward::ORM::Queries::Terms.column_terms(term) }.find do |column|
      !allowed.include?(Skyward::ORM::Statements.sql_name(column.table, column.alias_name))
    end
    return unless stranger

    raise ArgumentError,
          "#{@table} can't join #{join.table} on #{stranger.table}.#{stranger.name}, " \
          "since the query doesn't join #{stranger.table} yet"
  end

  # @rbs other: untyped
  # @rbs return: void
  def require_query(other)
    if other.is_a?(Skyward::ORM::Projection)
      raise ArgumentError,
            "#{@table} can't merge a projection, whose row class and expressions would have nowhere to go. " \
            'Merge the query before its select.'
    end
    return if other.is_a?(Skyward::ORM::Query)

    raise ArgumentError, "#{@table} can't merge #{other.inspect}, which isn't a query"
  end

  # @rbs plan: Skyward::ORM::Queries::Plan
  # @rbs return: void
  def require_same_rows(plan)
    return if plan.alias_name == @alias_name

    columns = Skyward::ORM::Queries::Terms.plan_terms(plan).flat_map do |term|
      Skyward::ORM::Queries::Terms.column_terms(term)
    end
    stray = columns.find do |column|
      column.qualified && column.table.table_name == @table.table_name && column.alias_name == plan.alias_name
    end
    return unless stray

    raise ArgumentError,
          "#{@table} can't merge a query that names #{stray.table}.#{stray.name} into one with a different table " \
          'alias, since it would mean other rows. Use column names, such as where(done: false), or the same alias'
  end

  # @rbs joins: Array[Join]
  # @rbs return: Array[Join]
  def merged_joins(joins)
    added = joins - @joins
    conflict = added.find { |join| names.include?(Skyward::ORM::Statements.join_name(join)) }
    if conflict
      raise ArgumentError,
            "#{@table} can't merge a different join of #{conflict.table}, " \
            "since #{Skyward::ORM::Statements.join_name(conflict)} is already in the query"
    end

    @joins + added
  end

  # @rbs return: Array[Symbol]
  def names = Skyward::ORM::Statements.sql_names(@table, @alias_name, @joins)

  # @rbs condition: (String | Skyward::ORM::Expression[bool] | Skyward::ORM::Queries::Clauses[untyped])?
  # @rbs values: Array[untyped]
  # @rbs conditions: Hash[Symbol, untyped]
  # @rbs return: Array[Skyward::ORM::Queries::Terms::term]
  def build(condition, values, conditions)
    Skyward::ORM::Statements.require_conditions(@table, conditions)
    given(condition, values) + conditions.flat_map { |column, value| Skyward::ORM::Queries::Terms.match(own(column), value) }
  end

  # @rbs condition: untyped
  # @rbs values: Array[untyped]
  # @rbs return: Array[Skyward::ORM::Queries::Terms::term]
  def given(condition, values)
    case condition
    when nil then []
    when String then [Skyward::ORM::Queries::Terms.fragment(condition, values)]
    when Skyward::ORM::Expression, Skyward::ORM::Queries::Clauses
      return condition.conditions if values.empty?

      raise ArgumentError, "#{@table} can't bind values beside an expression, which carries its own"
    else
      raise ArgumentError,
            "#{@table} can't match #{condition.inspect}, only columns, SQL or an expression. " \
            'Compare an expression with eq, not =='
    end
  end

  # @rbs name: Symbol
  # @rbs return: Skyward::ORM::Queries::Terms::Column
  def own(name) = Skyward::ORM::Queries::Terms::Column.new(table: @table, name:, qualified: false, alias_name: nil)

  # @rbs given: Symbol | Skyward::ORM::Expression[untyped] | Skyward::ORM::Queries::Terms::Ordering |
  #             Skyward::ORM::Queries::Clauses[untyped]
  # @rbs return: Skyward::ORM::Queries::Terms::Ordering
  def ordering(given)
    case given
    when Skyward::ORM::Queries::Terms::Ordering then given
    when Skyward::ORM::Expression, Skyward::ORM::Queries::Clauses
      Skyward::ORM::Queries::Terms::Ordering.new(term: given.term, direction: :asc)
    else
      Skyward::ORM::Statements.require_columns(@table, [given])
      Skyward::ORM::Queries::Terms::Ordering.new(term: own(given), direction: :asc)
    end
  end

  # @rbs method: Symbol
  # @rbs count: Integer
  # @rbs return: Integer
  def require_count(method, count)
    return count if count.is_a?(Integer) && !count.negative?

    raise ArgumentError, "#{@table} can't #{method} by #{count.inspect}, only by a non-negative Integer"
  end

  # @rbs row: Class
  # @rbs members: Array[Symbol]
  # @rbs expressed: Array[Symbol]
  # @rbs return: void
  def require_members(row, members, expressed)
    unknown = expressed - members
    raise ArgumentError, "#{row} has no field #{unknown.join(', ')} to take an expression" unless unknown.empty?

    unread = members - @table.schema.columns.keys - expressed
    return if unread.empty?

    raise ArgumentError, "#{@table} has no column #{unread.join(', ')}, so #{row} needs an expression for it"
  end

  # @rbs database: Skyward::ORM::Database
  # @rbs orders: Array[Skyward::ORM::Queries::Terms::Ordering]
  # @rbs limit: Integer?
  # @rbs return: [String, Array[untyped]]
  def statement(database, orders, limit)
    selecting(database, @row, @expressions, orders, limit) do |rendering, shaped|
      columns = Skyward::ORM::Tables::Columns.names(@row).map do |member|
        term = shaped.expressions.fetch(member, nil)
        term ? "#{rendering.operand(term)} AS #{Skyward::ORM::Statements.quote(member)}" : rendering.qualified(member)
      end
      "SELECT #{columns.join(', ')} #{rendering.from(shaped)}"
    end
  end

  # @rbs database: Skyward::ORM::Database
  # @rbs kind: Symbol | Class
  # @rbs expressions: Hash[Symbol, Skyward::ORM::Queries::Terms::term]
  # @rbs orders: Array[Skyward::ORM::Queries::Terms::Ordering]
  # @rbs limit: Integer?
  # @rbs &: (Skyward::ORM::Queries::Rendering rendering, Skyward::ORM::Queries::Plan shaped) -> String
  # @rbs return: [String, Array[untyped]]
  def selecting(database, kind, expressions, orders, limit)
    adapter = database.adapter
    given = plan(expressions:, orders:, limit:)
    bindings = Skyward::ORM::Queries::Terms.bindings(adapter) { Skyward::ORM::Queries::Terms.grouped(given) }
    shaped, binds = Skyward::ORM::Queries::Terms.shape_plan(adapter, given, bindings:)
    sql = database.cached_sql([kind, shaped]) do
      rendering = Skyward::ORM::Queries::Rendering.new(adapter, @table, shaped.joins, alias_name: @alias_name)
      yield(rendering, shaped)
    end
    [sql, bindings ? bindings.values : binds]
  end

  # @rbs orders: Array[Skyward::ORM::Queries::Terms::Ordering]
  # @rbs limit: Integer?
  # @rbs return: Array[untyped]
  def rows(orders, limit)
    database = @session.database
    prepare(database)
    decode = database.decoder(@table, @row, @expressions.keys)
    sql, binds = statement(database, orders, limit)
    database.execute(sql, binds).map(&decode)
  end

  # @rbs return: Array[singleton(Skyward::ORM::Record)]
  def tables = [@table, *@joins.map(&:table)]

  # @rbs database: Skyward::ORM::Database
  # @rbs return: void
  def prepare(database) = tables.each { |table| database.prepare(table) }
end
