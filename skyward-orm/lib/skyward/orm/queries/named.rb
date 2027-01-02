# frozen_string_literal: true

# @rbs generic R
class Skyward::ORM::Queries::Named
  include Skyward::ORM::Queries::Starting #[R]

  # @dynamic source
  attr_reader :source #: Skyward::ORM::Queries::Source

  # @rbs @session: Skyward::ORM::Connection::Session

  # @rbs name: untyped
  # @rbs definition: Skyward::ORM::Queries::Plan
  # @rbs session: Skyward::ORM::Connection::Session
  # @rbs return: void
  def initialize(name, definition, session:)
    raise ArgumentError, "A query's name must be a Symbol, such as :t, not #{name.inspect}" unless name.is_a?(Symbol)

    derived = Skyward::ORM::Queries::Derived.new(name, definition.row)
    @source = Skyward::ORM::Queries::Source.new(table: derived, alias_name: nil, definition:)
    @session = session
    freeze
  end

  # @rbs return: String
  def inspect = @source.table.to_s

  # @rbs column: Symbol
  # @rbs return: Skyward::ORM::Expression[untyped]
  def [](column) = Skyward::ORM::Statements.column_expression(@source.table, column, nil)

  # @rbs return: Skyward::ORM::Query[R]
  def all
    derived = @source.table #: Skyward::ORM::Queries::Derived
    Skyward::ORM::Query.new(@source, @session, row: derived.row)
  end
end
