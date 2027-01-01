# frozen_string_literal: true

# @rbs generic R
module Skyward::ORM::Queries::Clauses
  # @rbs!
  #   type parts = [singleton(Skyward::ORM::Record), Array[Join], bool, Array[Skyward::ORM::Queries::Terms::term],
  #                 Array[Skyward::ORM::Queries::Terms::Ordering], Array[Symbol], Integer?, Integer?]

  DIRECTIONS = %i[asc desc].freeze #: Array[Skyward::ORM::Queries::Terms::direction]

  COUNT = Skyward::ORM::Tables::Column.new(
    name: :count, type: :integer, nullable: false, union: [], element: nil
  ) #: Skyward::ORM::Tables::Column

  Join = Data.define(
    :keyword, #: String
    :table, #: singleton(Skyward::ORM::Record)
    :on #: Hash[Symbol, Symbol]
  )

  # @rbs @table: singleton(Skyward::ORM::Record)
  # @rbs @session: Skyward::ORM::Connection::Session
  # @rbs @joins: Array[Join]
  # @rbs @row: Class
  # @rbs @expressions: Hash[Symbol, Skyward::ORM::Queries::Terms::term]
  # @rbs @narrowed: bool
  # @rbs @conditions: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs @orders: Array[Skyward::ORM::Queries::Terms::Ordering]
  # @rbs @groups: Array[Symbol]
  # @rbs @limit: Integer?
  # @rbs @offset: Integer?

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs session: Skyward::ORM::Connection::Session
  # @rbs joins: Array[Join]
  # @rbs row: Class
  # @rbs expressions: Hash[Symbol, Skyward::ORM::Queries::Terms::term]
  # @rbs narrowed: bool
  # @rbs conditions: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs orders: Array[Skyward::ORM::Queries::Terms::Ordering]
  # @rbs groups: Array[Symbol]
  # @rbs limit: Integer?
  # @rbs offset: Integer?
  # @rbs return: void
  def initialize(
    table,
    session,
    joins: [],
    row: table,
    expressions: {},
    narrowed: false,
    conditions: [],
    orders: [],
    groups: [],
    limit: nil,
    offset: nil
  )
    @table = table
    @session = session
    @joins = [*joins].freeze
    @row = row
    @expressions = expressions.dup.freeze
    @narrowed = narrowed
    @conditions = [*conditions].freeze
    @orders = [*orders].freeze
    @groups = [*groups].freeze
    @limit = limit
    @offset = offset
    freeze
  end

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs **on: Symbol
  # @rbs return: self
  def join(table, **on) = with(joins: [*@joins, joined('JOIN', table, on)])

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs **on: Symbol
  # @rbs return: self
  def left_join(table, **on) = with(joins: [*@joins, joined('LEFT JOIN', table, on)])

  # @rbs condition: (String | Skyward::ORM::Expression[bool])?
  # @rbs *values: untyped
  # @rbs **conditions: untyped
  # @rbs return: self
  def where(condition = nil, *values, **conditions)
    with(narrowed: true, conditions: @conditions + build(condition, values, conditions))
  end

  # @rbs condition: (String | Skyward::ORM::Expression[bool])?
  # @rbs *values: untyped
  # @rbs **conditions: untyped
  # @rbs return: self
  def exclude(condition = nil, *values, **conditions)
    built = build(condition, values, conditions)
    return with(narrowed: true) if built.empty?

    with(narrowed: true, conditions: [*@conditions, Skyward::ORM::Queries::Terms::Negation.new(conditions: built)])
  end

  # @rbs condition: (String | Skyward::ORM::Expression[bool])?
  # @rbs *values: untyped
  # @rbs **conditions: untyped
  # @rbs return: self
  def or(condition = nil, *values, **conditions)
    raise ArgumentError, "#{@table} has no conditions to or with. Start with where or exclude." if @conditions.empty?

    built = build(condition, values, conditions)
    raise ArgumentError, "#{@table} has nothing to or with. Give or conditions or SQL." if built.empty?

    with(conditions: [Skyward::ORM::Queries::Terms::Disjunction.new(left: @conditions, right: built)])
  end

  # @rbs *columns: Symbol | Skyward::ORM::Expression[untyped] | Skyward::ORM::Queries::Terms::Ordering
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

  # @rbs *columns: Symbol
  # @rbs return: self
  def group(*columns)
    Skyward::ORM::Statements.require_columns(@table, columns)
    with(groups: @groups + columns)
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
    table, joins, narrowed, conditions, orders, groups, limit, offset = other.parts
    raise ArgumentError, "#{@table} can't merge a query of #{table}, a different table class" unless table == @table

    with(
      joins: merged_joins(joins),
      narrowed: @narrowed || narrowed,
      conditions: @conditions + conditions,
      orders: @orders + orders,
      groups: @groups + groups,
      limit: limit || @limit,
      offset: offset || @offset
    )
  end

  # @rbs [S] (Skyward::ORM::_Row[S] row, **String | Skyward::ORM::Expression[untyped] expressions)
  #    -> Skyward::ORM::Projection[S]
  def select(row, **expressions)
    klass = row #: Class
    members = Skyward::ORM::Tables::Columns.names(klass)
    require_members(klass, members, expressions.keys)
    terms = expressions.slice(*members).transform_values do |given|
      given.is_a?(Skyward::ORM::Expression) ? given.term : Skyward::ORM::Queries::Terms::Raw.new(sql: given)
    end
    with(query: Skyward::ORM::Projection, row: klass, expressions: terms)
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
    sql, binds = selecting(database, :count, {}, [], @limit) do |_, _, from|
      counted = @groups.empty? && @limit.nil? && @offset.nil? ? from.call : %(FROM (SELECT 1 #{from.call}) AS "counted")
      "SELECT COUNT(*) #{counted}"
    end
    database.adapter.decode(COUNT, database.execute(sql, binds).fetch(0).fetch(0))
  end

  # @rbs return: bool
  def exists?
    database = @session.database
    prepare(database)
    sql, binds = selecting(database, :exists, {}, [], [@limit, 1].compact.min) do |_, _, from|
      "SELECT 1 #{from.call}"
    end
    !database.execute(sql, binds).empty?
  end

  # @rbs return: [String, Array[untyped]]
  def to_sql = statement(@session.database, @orders, @limit)

  protected

  # @rbs return: parts
  def parts = [@table, @joins, @narrowed, @conditions, @orders, @groups, @limit, @offset]

  private

  # @rbs query: singleton(Skyward::ORM::Query) | singleton(Skyward::ORM::Projection)
  # @rbs joins: Array[Join]
  # @rbs row: Class
  # @rbs expressions: Hash[Symbol, Skyward::ORM::Queries::Terms::term]
  # @rbs narrowed: bool
  # @rbs conditions: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs orders: Array[Skyward::ORM::Queries::Terms::Ordering]
  # @rbs groups: Array[Symbol]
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
    limit: @limit,
    offset: @offset
  )
    query.new(@table, @session, joins:, row:, expressions:, narrowed:, conditions:, orders:, groups:, limit:, offset:)
  end

  # @rbs keyword: String
  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs on: Hash[Symbol, Symbol]
  # @rbs return: Join
  def joined(keyword, table, on)
    unless table.is_a?(Class) && table < Skyward::ORM::Record && table.schema.table
      raise ArgumentError, "#{@table} can't join #{table.inspect}, which isn't a table class"
    end
    if present?(table)
      raise ArgumentError, "#{@table} can't join #{table}, since #{table.table_name} is already in the query"
    end
    raise ArgumentError, "#{@table} can't join #{table} on nothing. Give it columns, such as list_id: :id" if on.empty?

    Skyward::ORM::Statements.require_columns(@table, on.keys)
    Skyward::ORM::Statements.require_columns(table, on.values)
    Join.new(keyword:, table:, on:)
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

  # @rbs joins: Array[Join]
  # @rbs return: Array[Join]
  def merged_joins(joins)
    added = joins - @joins
    conflict = added.find { |join| present?(join.table) }
    if conflict
      raise ArgumentError,
            "#{@table} can't merge a different join of #{conflict.table}, " \
            "since #{conflict.table.table_name} is already in the query"
    end

    @joins + added
  end

  # @rbs condition: (String | Skyward::ORM::Expression[bool])?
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
    when Skyward::ORM::Expression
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
  def own(name) = Skyward::ORM::Queries::Terms::Column.new(table: @table, name:, qualified: false)

  # @rbs given: Symbol | Skyward::ORM::Expression[untyped] | Skyward::ORM::Queries::Terms::Ordering
  # @rbs return: Skyward::ORM::Queries::Terms::Ordering
  def ordering(given)
    case given
    when Skyward::ORM::Queries::Terms::Ordering then given
    when Skyward::ORM::Expression then Skyward::ORM::Queries::Terms::Ordering.new(term: given.term, direction: :asc)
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
    selecting(database, @row, @expressions, orders, limit) do |rendering, expressions, from|
      columns = Skyward::ORM::Tables::Columns.names(@row).map do |member|
        term = expressions.fetch(member, nil)
        term ? "#{rendering.operand(term)} AS #{Skyward::ORM::Statements.quote(member)}" : rendering.qualified(member)
      end
      "SELECT #{columns.join(', ')} #{from.call}"
    end
  end

  # @rbs database: Skyward::ORM::Database
  # @rbs kind: Symbol | Class
  # @rbs expressions: Hash[Symbol, Skyward::ORM::Queries::Terms::term]
  # @rbs orders: Array[Skyward::ORM::Queries::Terms::Ordering]
  # @rbs limit: Integer?
  # @rbs &: (Skyward::ORM::Queries::Rendering rendering, Hash[Symbol, Skyward::ORM::Queries::Terms::term] shaped,
  #    ^() -> String from) -> String
  # @rbs return: [String, Array[untyped]]
  def selecting(database, kind, expressions, orders, limit)
    adapter = database.adapter
    expressed, expressed_binds = Skyward::ORM::Queries::Terms.shapes(adapter, expressions.values)
    conditions, condition_binds = Skyward::ORM::Queries::Terms.shapes(adapter, @conditions)
    ordering, order_binds = Skyward::ORM::Queries::Terms.order_shapes(adapter, orders)
    shaped = expressions.keys.zip(expressed).to_h
    joins = @joins.map { |join| [join.keyword, join.table, join.on.to_a] }
    key = [kind, shaped, @table, joins, ordering, @groups, limit.nil?, @offset.nil?, conditions]
    sql = database.cached_sql(key) do
      rendering = Skyward::ORM::Queries::Rendering.new(adapter, @table, @joins)
      yield(rendering, shaped, -> { from(adapter, rendering, conditions, ordering, limit) })
    end
    [sql, expressed_binds + condition_binds + order_binds + [limit, @offset].compact]
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs rendering: Skyward::ORM::Queries::Rendering
  # @rbs conditions: Array[Skyward::ORM::Queries::Terms::term]
  # @rbs ordering: Array[Skyward::ORM::Queries::Terms::Ordering]
  # @rbs limit: Integer?
  # @rbs return: String
  def from(adapter, rendering, conditions, ordering, limit)
    [
      "FROM #{Skyward::ORM::Statements.quote(@table.table_name)}",
      *@joins.map { |join| joining(rendering, join) },
      rendering.where(conditions),
      ("GROUP BY #{@groups.map { |column| rendering.qualified(column) }.join(', ')}" unless @groups.empty?),
      ("ORDER BY #{ordering.map { |order| rendering.ordered(order) }.join(', ')}" unless ordering.empty?),
      limit ? "LIMIT #{rendering.placeholder}" : (adapter.unlimited if @offset),
      ("OFFSET #{rendering.placeholder}" if @offset)
    ].compact.join(' ')
  end

  # @rbs rendering: Skyward::ORM::Queries::Rendering
  # @rbs join: Join
  # @rbs return: String
  def joining(rendering, join)
    on = join.on.map { |column, joined| "#{rendering.qualified(column)} = #{rendering.qualified(joined, join.table)}" }
    "#{join.keyword} #{Skyward::ORM::Statements.quote(join.table.table_name)} ON #{on.join(' AND ')}"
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

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs return: bool
  def present?(table) = Skyward::ORM::Queries::Terms.among?(tables, table)

  # @rbs database: Skyward::ORM::Database
  # @rbs return: void
  def prepare(database) = tables.each { |table| database.prepare(table) }
end
