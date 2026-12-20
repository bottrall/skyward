# frozen_string_literal: true

class Skyward::API::Middleware::LineLogger
  # @rbs @io: IO

  # @rbs io: IO
  # @rbs return: void
  def initialize(io)
    @io = io
    freeze
  end

  # @rbs message: String
  # @rbs return: void
  def info(message)
    @io.write("#{message}\n")
    @io.flush
  end
end
