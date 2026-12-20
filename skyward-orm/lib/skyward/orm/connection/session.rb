# frozen_string_literal: true

class Skyward::ORM::Connection::Session
  # @rbs @database: Skyward::ORM::Database?
  # @rbs @check: bool
  # @rbs @current: Symbol
  # @rbs @holding: Symbol

  # @rbs return: void
  def initialize
    @check = true
    @current = :"skyward_orm_database_#{object_id}"
    @holding = :"skyward_orm_holding_#{object_id}"
  end

  # @rbs database: Skyward::ORM::Database
  # @rbs return: Skyward::ORM::Database
  def connect(database)
    @database = database
  end

  # @rbs return: Skyward::ORM::Database
  def database
    current = Fiber[@current] #: Skyward::ORM::Database?
    current || @database || raise(
      Skyward::Core::BootError,
      "Skyward ORM isn't connected. Call Skyward.connect(url) where your app boots."
    )
  end

  # @rbs [T] (Skyward::ORM::Database database) { () -> T } -> T
  def using(database)
    outer = Fiber[@current] #: Skyward::ORM::Database?
    Fiber[@current] = database
    begin
      hold_also(database)
      yield
    ensure
      Fiber[@current] = outer
    end
  end

  # @rbs return: void
  def hold
    held = database
    Thread.current[@holding] = [held]
    held.hold
  end

  # @rbs return: void
  def release
    holding = Thread.current[@holding] #: Array[Skyward::ORM::Database]?
    return unless holding

    Thread.current[@holding] = nil
    release_each(holding)
  end

  # @rbs return: bool
  def check? = @check

  # @rbs [T] () { () -> T } -> T
  def without_check
    @check = false
    yield
  ensure
    @check = true
  end

  private

  # @rbs database: Skyward::ORM::Database
  # @rbs return: void
  def hold_also(database)
    holding = Thread.current[@holding] #: Array[Skyward::ORM::Database]?
    return unless holding && !holding.include?(database)

    Thread.current[@holding] = [*holding, database]
    database.hold
  end

  # @rbs databases: Array[Skyward::ORM::Database]
  # @rbs return: void
  def release_each(databases)
    return if databases.empty?

    begin
      databases.fetch(0).release
    ensure
      release_each(databases.drop(1))
    end
  end
end
