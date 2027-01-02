# frozen_string_literal: true

module Skyward::ORM::Tables::Declared
  extend self

  ANY_TABLE = '::Skyward::ORM::Queries::joinable' #: String

  EXPRESSION = '::Skyward::ORM::Expression' #: String

  QUERY = '::Skyward::ORM::Queries::Clauses[untyped]' #: String

  ROW = "[S] (::Skyward::ORM::_Row[S] row, **::String | #{EXPRESSION}[untyped] | #{QUERY} expressions) -> Rows[S]".freeze #: String

  NUMBERS = { float: '::Float | ::Integer', decimal: '::BigDecimal | ::Integer' }.freeze #: Hash[Symbol, String]

  # @rbs classes: Array[singleton(Skyward::ORM::Record)]
  # @rbs return: Array[Skyward::Core::Signatures::Declaration]
  def declarations(classes)
    classes.map { |klass| Skyward::Core::Signatures::Declaration.new(klass:, body: body(klass)) }
  end

  private

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs return: Array[String]
  def body(klass)
    fields = klass.fields
    return [] if fields.empty?

    row = "::#{klass.name}"
    readers = Skyward::Core::Signatures::Declared.readers(fields)
    changes = Skyward::Core::Signatures::Declared.changes(fields)
    every = Skyward::Core::Signatures::Declared.keywords(fields, optional: ->(_) { false })
    record = Skyward::Core::Signatures::Declared.record(fields)
    [
      *Skyward::Core::Signatures::Declared.aliases(fields),
      *nested('module Fields', readers + ["def with: (#{changes}) -> #{row}", record]),
      'include Fields',
      *nested("class Query < ::Skyward::ORM::Query[#{row}]", reads(klass, "#{row}?") + [update(klass)]),
      *nested('class Rows[R] < ::Skyward::ORM::Projection[R]', reads(klass, 'R?')),
      *nested(
        "class Insertion[Skipped] < ::Skyward::ORM::Writes::Insertion[#{row}, Skipped]",
        conflicts(klass, 'Insertion[nil]', 'Insertion[bot]')
      ),
      *nested(
        "class BulkInsertion < ::Skyward::ORM::Writes::BulkInsertion[#{row}]",
        conflicts(klass, 'BulkInsertion', 'BulkInsertion')
      ),
      *nested('module Table', table(klass, row)),
      'extend Table',
      "def self.new: (#{every}) -> instance"
    ]
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs row: String
  # @rbs return: Array[String]
  def table(klass, row)
    [
      "def []: #{columns(klass)}",
      'def all: () -> Query',
      join_declaration('join'),
      join_declaration('left_join'),
      "def cross_join: (#{ANY_TABLE} table) -> Query",
      "def where: (#{conditions(klass)}) -> Query",
      "def exclude: (#{conditions(klass)}) -> Query",
      "def order: (#{orders(klass)}) -> Query",
      'def with: (*::Skyward::ORM::Queries::Named[untyped] queries) -> Query',
      "def find_by: (#{matches(klass)}) -> #{row}?",
      "def select: #{ROW}",
      insert(klass),
      'def insert_all: (::Array[::Hash[::Symbol, untyped]] rows) -> BulkInsertion'
    ]
  end

  # @rbs name: String
  # @rbs return: String
  def join_declaration(name)
    "def #{name}: (#{ANY_TABLE} table, " \
      "?(::String | #{EXPRESSION}[bool] | #{QUERY})? condition, *untyped values, **::Symbol on) -> Query"
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs return: String
  def columns(klass)
    klass.fields.map do |field|
      column = klass.schema.columns.fetch(field.name)
      type = Skyward::ORM::Tables::Values::WHOLE.key?(column.type) ? 'bot' : present(column, field)
      "(#{field.name.inspect}) -> #{EXPRESSION}[#{type}]"
    end.join(' | ')
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs found: String
  # @rbs return: Array[String]
  def reads(klass, found)
    [
      *%w[where exclude or having].map { |name| "def #{name}: (#{conditions(klass)}) -> self" },
      "def order: (#{orders(klass)}) -> self",
      "def group: (*(#{names(klass)} | #{EXPRESSION}[untyped]) columns) -> self",
      "def find_by: (#{matches(klass)}) -> #{found}",
      "def select: #{ROW}"
    ]
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs return: String
  def update(klass)
    values = klass.fields.map { |field| "?#{field.name}: #{written(klass, field)}" }.join(', ')
    "def update: (#{values}) -> ::Skyward::ORM::Writes::Modification[::#{klass.name}]"
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs skipping: String
  # @rbs updating: String
  # @rbs return: Array[String]
  def conflicts(klass, skipping, updating)
    columns = names(klass)
    [
      "def on_conflict_do_nothing: (*(#{columns}) columns) -> #{skipping}",
      "def on_conflict_do_update: (*(#{columns}) columns, set: ::Array[#{columns}]) -> #{updating}"
    ]
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs return: String
  def insert(klass)
    schema = klass.schema
    values = klass.fields.map do |field|
      optional = Skyward::ORM::Tables::Columns.optional?(schema, schema.columns.fetch(field.name))
      "#{'?' if optional}#{field.name}: #{written(klass, field)}"
    end.join(', ')
    "def insert: (#{values}) -> Insertion[bot]"
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs return: String
  def conditions(klass)
    "?(::String | #{EXPRESSION}[bool] | #{QUERY})? condition, *untyped values, #{matches(klass)}"
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs return: String
  def matches(klass) = klass.fields.map { |field| "?#{field.name}: #{matched(klass, field)}" }.join(', ')

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs field: Skyward::Core::Types::Field
  # @rbs return: String
  def matched(klass, field)
    column = klass.schema.columns.fetch(field.name)
    return 'nil' if Skyward::ORM::Tables::Values::WHOLE.key?(column.type)

    item = written(klass, field)
    [item, "::Array[#{item}]", "::Range[(#{present(column, field)})?]", QUERY].join(' | ')
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs field: Skyward::Core::Types::Field
  # @rbs return: String
  def written(klass, field)
    column = klass.schema.columns.fetch(field.name)
    column.nullable ? "(#{present(column, field)})?" : present(column, field)
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs field: Skyward::Core::Types::Field
  # @rbs return: String
  def present(column, field)
    NUMBERS.fetch(column.type) do
      Skyward::Core::Types.written(Skyward::Core::Types.present(field.type), root: '::')
    end
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs return: String
  def orders(klass)
    directions = klass.fields.map { |field| "?#{field.name}: :asc | :desc" }
    given = "#{names(klass)} | #{EXPRESSION}[untyped] | ::Skyward::ORM::Queries::Terms::Ordering | #{QUERY}"
    "*(#{given}) columns, #{directions.join(', ')}"
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs return: String
  def names(klass) = klass.fields.map { |field| field.name.inspect }.join(' | ')

  # @rbs header: String
  # @rbs body: Array[String]
  # @rbs return: Array[String]
  def nested(header, body) = [header, *body.map { |line| "  #{line}" }, 'end']
end
