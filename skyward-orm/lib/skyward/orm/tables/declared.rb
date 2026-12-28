# frozen_string_literal: true

module Skyward::ORM::Tables::Declared
  extend self

  VIOLATION = '::Skyward::ORM::Violation' #: String

  ANY_TABLE = 'singleton(::Skyward::ORM::Record)' #: String

  ROW = '[S] (::Skyward::ORM::_Row[S] row, **::String expressions) -> Rows[S]' #: String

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
      *nested("class Query < ::Skyward::ORM::Query[#{row}]", reads(klass, "#{row}?") + updates(klass, '::Integer')),
      *nested(
        'class Rows[R] < ::Skyward::ORM::Projection[R]',
        reads(klass, 'R?') + inserts(klass, 'R', 'R?', '::Array[R]') + updates(klass, '::Array[R]')
      ),
      *nested('class Insertion[One, Many] < ::Skyward::ORM::Insertion[One, Many]', insert(klass, 'One')),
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
      'def all: () -> Query',
      "def join: (#{ANY_TABLE} table, **::Symbol on) -> Query",
      "def left_join: (#{ANY_TABLE} table, **::Symbol on) -> Query",
      "def where: (#{conditions(klass)}) -> Query",
      "def exclude: (#{conditions(klass)}) -> Query",
      "def order: (#{orders(klass)}) -> Query",
      "def find_by: (#{matches(klass)}) -> #{row}?",
      "def into: #{ROW}",
      *inserts(klass, '::Integer', '::Integer', '::Integer')
    ]
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs found: String
  # @rbs return: Array[String]
  def reads(klass, found)
    [
      *%w[where exclude or].map { |name| "def #{name}: (#{conditions(klass)}) -> self" },
      "def order: (#{orders(klass)}) -> self",
      "def group: (*(#{names(klass)}) columns) -> self",
      "def find_by: (#{matches(klass)}) -> #{found}",
      "def into: #{ROW}"
    ]
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs changed: String
  # @rbs return: Array[String]
  def updates(klass, changed)
    values = klass.fields.map { |field| "?#{field.name}: #{written(klass, field)}" }.join(', ')
    [
      "def update: (#{values}) -> (#{changed} | #{VIOLATION})",
      "def update!: (#{values}) -> #{changed}"
    ]
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs one: String
  # @rbs maybe: String
  # @rbs many: String
  # @rbs return: Array[String]
  def inserts(klass, one, maybe, many)
    columns = names(klass)
    [
      *insert(klass, one),
      "def on_conflict_do_nothing: (*(#{columns}) columns) -> Insertion[#{maybe}, #{many}]",
      "def on_conflict_do_update: (*(#{columns}) columns, set: ::Array[#{columns}]) -> Insertion[#{one}, #{many}]"
    ]
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs one: String
  # @rbs return: Array[String]
  def insert(klass, one)
    schema = klass.schema
    values = klass.fields.map do |field|
      optional = Skyward::ORM::Tables::Columns.optional?(schema, schema.columns.fetch(field.name))
      "#{'?' if optional}#{field.name}: #{written(klass, field)}"
    end.join(', ')
    ["def insert: (#{values}) -> (#{one} | #{VIOLATION})", "def insert!: (#{values}) -> #{one}"]
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs return: String
  def conditions(klass) = "?::String? sql, *untyped values, #{matches(klass)}"

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs return: String
  def matches(klass) = klass.fields.map { |field| "?#{field.name}: #{matched(klass, field)}" }.join(', ')

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs field: Skyward::Core::Types::Field
  # @rbs return: String
  def matched(klass, field)
    column = klass.schema.columns.fetch(field.name)
    return 'nil' if %i[array json].include?(column.type)

    item = written(klass, field)
    [item, "::Array[#{item}]", "::Range[(#{present(column, field)})?]"].join(' | ')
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
    "*(#{names(klass)}) columns, #{directions.join(', ')}"
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs return: String
  def names(klass) = klass.fields.map { |field| field.name.inspect }.join(' | ')

  # @rbs header: String
  # @rbs body: Array[String]
  # @rbs return: Array[String]
  def nested(header, body) = [header, *body.map { |line| "  #{line}" }, 'end']
end
