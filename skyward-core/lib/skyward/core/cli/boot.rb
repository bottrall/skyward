# frozen_string_literal: true

class Skyward::Core::CLI::Boot
  # @rbs @database: bool

  # @rbs return: void
  def initialize
    @database = true
  end

  # @rbs return: bool
  def database? = @database

  # @rbs [T] () { () -> T } -> T
  def without_database
    @database = false
    yield
  ensure
    @database = true
  end
end
