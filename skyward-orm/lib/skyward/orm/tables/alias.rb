# frozen_string_literal: true

class Skyward::ORM::Tables::Alias
  include Skyward::ORM::Queries::Starting #[untyped]

  # @dynamic table, name
  attr_reader :table #: singleton(Skyward::ORM::Record)
  attr_reader :name #: Symbol

  # @rbs @session: Skyward::ORM::Connection::Session

  # @rbs table: singleton(Skyward::ORM::Record)
  # @rbs name: untyped
  # @rbs session: Skyward::ORM::Connection::Session
  # @rbs return: void
  def initialize(table, name, session: Skyward::ORM::Connection::SESSION)
    raise ArgumentError, "A table alias must be a Symbol, such as :t, not #{name.inspect}" unless name.is_a?(Symbol)

    @table = table
    @name = name
    @session = session
    freeze
  end

  # @rbs return: String
  def inspect = Skyward::ORM::Statements.described(@table, @name)

  # @rbs column: Symbol
  # @rbs return: Skyward::ORM::Expression[untyped]
  def [](column) = Skyward::ORM::Statements.column_expression(@table, column, @name)

  # @rbs return: Skyward::ORM::Queries::Source
  def source = Skyward::ORM::Queries::Source.new(table: @table, alias_name: @name, definition: nil)

  # @rbs return: Skyward::ORM::Query[untyped]
  def all = Skyward::ORM::Query.new(source, @session)
end
