# frozen_string_literal: true

# @rbs module-self Module
module Skyward::ORM::Tables::Declarations
  include Skyward::Core::Types::Words
  include Skyward::Core::Types::Shape

  EMPTY = Skyward::ORM::Tables::Schema.new(
    table: nil,
    primary_key: :id,
    columns: {},
    references: [],
    defaults: {},
    checks: [],
    uniques: [],
    indexes: []
  ) #: Skyward::ORM::Tables::Schema

  ON_DELETE = %i[cascade restrict set_null set_default no_action].freeze #: Array[Skyward::ORM::Tables::on_delete]

  # @rbs @schema: Skyward::ORM::Tables::Schema?
  # @rbs @locations: Hash[[Symbol, Symbol], [String, Integer]]?

  # @rbs return: Skyward::ORM::Tables::Schema
  def schema = @schema || EMPTY

  # @rbs declaration: Symbol
  # @rbs name: Symbol
  # @rbs return: [String, Integer]?
  def declared_at(declaration, name) = @locations&.[]([declaration, name])

  # @rbs return: Symbol
  def table_name
    schema.table || raise(
      Skyward::Core::BootError,
      Skyward::ORM::Tables::Sources.explain(
        "#{self} has no table. Add `table :name` to its body.",
        [Skyward::ORM::Tables::Sources.class_name(self)]
      )
    )
  end

  # @rbs name: Symbol
  # @rbs return: void
  def table(name)
    refuse(:table, [name], "the table's name must be a Symbol, such as :todos") unless symbol?(name)
    declare(:table, [name], table: name)
  end

  # @rbs name: Symbol
  # @rbs type: Skyward::Core::Types::spec
  # @rbs description: String
  # @rbs default: untyped
  # @rbs length: Range[Integer?]?
  # @rbs range: Range[Integer?]?
  # @rbs example: untyped
  # @rbs references: singleton(Skyward::ORM::Record)?
  # @rbs on_delete: Skyward::ORM::Tables::on_delete?
  # @rbs return: void
  def field(
    name,
    type,
    description:,
    default: nil,
    length: nil,
    range: nil,
    example: nil,
    references: nil,
    on_delete: nil
  )
    problem = unreferenceable(references, on_delete)
    refuse(:field, [name], problem) if problem

    value = default unless default.is_a?(Skyward::ORM::Tables::SQL)
    added = Skyward::Core::Types::Fields.build(name, type, description:, default: value, length:, range:, example:)
    column = Skyward::ORM::Tables::Columns.read(added)
    refuse(:field, [name], "length: can't limit a list in a table") if column.type == :array && added.length

    add_fields([added])
    add_reader(name)
    declare(:field, [name], **field_changes(column, added, default, references, on_delete))
  rescue Skyward::Core::Types::Invalid => e
    refuse(:field, [name], e.message)
  end

  # @rbs column: Symbol
  # @rbs return: void
  def primary_key(column)
    problem = unnamed([column])
    refuse(:primary_key, [column], problem) if problem
    declare(:primary_key, [column], primary_key: column)
  end

  # @rbs *columns: Symbol
  # @rbs return: void
  def unique(*columns)
    problem = unnamed(columns)
    refuse(:unique, columns, problem) if problem
    declare(:unique, columns, uniques: [*schema.uniques, columns.freeze].freeze)
  end

  # @rbs column: Symbol
  # @rbs rule: Skyward::ORM::Tables::SQL
  # @rbs return: void
  def check(column, rule)
    problem = unnamed([column]) || unwritten(rule)
    refuse(:check, [column], problem) if problem
    declare(:check, [column], checks: [*schema.checks, Skyward::ORM::Tables::Check.new(column:, rule:)].freeze)
  end

  # @rbs *columns: Symbol
  # @rbs return: void
  def index(*columns)
    problem = unnamed(columns)
    refuse(:index, columns, problem) if problem
    declare(:index, columns, indexes: [*schema.indexes, columns.freeze].freeze)
  end

  private

  # @rbs methods: Array[Symbol]
  # @rbs return: void
  def remove_own_methods(methods)
    (methods & (instance_methods(false) + private_instance_methods(false))).each { |method| remove_method(method) }
  end

  # @rbs declaration: Symbol
  # @rbs names: Array[Symbol]
  # @rbs **changes: untyped
  # @rbs return: void
  def declare(declaration, names, **changes)
    @schema = schema.with(**changes)
    locations = caller_locations(2, 1) #: Array[Thread::Backtrace::Location]
    class_body = locations.fetch(0)
    path = class_body.absolute_path
    return unless name && path

    located = names.to_h do |named|
      [[declaration, named], [path, class_body.lineno]] #: [[Symbol, Symbol], [String, Integer]]
    end
    @locations = (@locations || {}).merge(located)
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs added: Skyward::Core::Types::Field
  # @rbs default: untyped
  # @rbs references: singleton(Skyward::ORM::Record)?
  # @rbs on_delete: Skyward::ORM::Tables::on_delete?
  # @rbs return: Hash[Symbol, untyped]
  def field_changes(column, added, default, references, on_delete)
    name = added.name
    reference = [Skyward::ORM::Tables::Reference.new(column: name, table: references, on_delete:)] if references
    {
      columns: { **schema.columns, name => column }.freeze,
      defaults: (default.nil? ? schema.defaults : { **schema.defaults, name => default }).freeze,
      references: (schema.references + reference.to_a).freeze,
      checks: (schema.checks + Skyward::ORM::Tables::Declarations::Limits.checks(added)).freeze
    }
  end

  # @rbs name: Symbol
  # @rbs return: void
  def add_reader(name)
    attr_reader(name)

    (Skyward::ORM::Tables::Rows::METHODS & (instance_methods(false) + private_instance_methods(false)))
      .each { |method| remove_method(method) }
    class_eval(Skyward::ORM::Tables::Rows.source(fields.map(&:name)), __FILE__, __LINE__)
  end

  # @rbs declaration: Symbol
  # @rbs arguments: Array[untyped]
  # @rbs problem: String
  # @rbs return: bot
  def refuse(declaration, arguments, problem)
    raise ArgumentError, "#{self} #{"#{declaration} #{arguments.map(&:inspect).join(', ')}".rstrip}: #{problem}"
  end

  # @rbs value: untyped
  # @rbs return: bool
  def symbol?(value) = value.is_a?(Symbol)

  # @rbs columns: Array[untyped]
  # @rbs return: String?
  def unnamed(columns)
    if columns.empty? then 'it needs at least one column'
    elsif !columns.all?(Symbol) then "a column's name must be a Symbol, such as :title"
    end
  end

  # @rbs table: untyped
  # @rbs on_delete: untyped
  # @rbs return: String?
  def unreferenceable(table, on_delete)
    if table.nil? then ('on_delete: needs references:' if on_delete)
    elsif !table.is_a?(Class) || !(table < Skyward::ORM::Record)
      "it references #{table.inspect}, which isn't a table class"
    elsif !on_delete.nil? && !ON_DELETE.include?(on_delete)
      "on_delete: is #{on_delete.inspect}, but it can only be :#{ON_DELETE.join(', :')} or nil"
    end
  end

  # @rbs rule: untyped
  # @rbs return: String?
  def unwritten(rule)
    case rule
    when Skyward::ORM::Tables::SQL then nil
    when String then "write the SQL as Skyward.sql(#{rule.inspect}), not a plain String"
    else "it takes Skyward.sql(\"...\"), not #{rule.inspect}"
    end
  end
end
