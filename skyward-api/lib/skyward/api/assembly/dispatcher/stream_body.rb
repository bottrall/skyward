# frozen_string_literal: true

class Skyward::API::Assembly::Dispatcher::StreamBody
  # @rbs @block: ^(Skyward::API::ByteStream) -> void
  # @rbs @report: ^(StandardError) -> void

  # @rbs block: ^(Skyward::API::ByteStream) -> void
  # @rbs report: ^(StandardError) -> void
  # @rbs return: void
  def initialize(block, report:)
    @block = block
    @report = report
    freeze
  end

  # @rbs stream: Skyward::API::_Stream
  # @rbs return: void
  def call(stream)
    error = produce(stream)
    error ? cut_short(stream, error) : stream.close
  end

  private

  # @rbs stream: Skyward::API::_Stream
  # @rbs return: StandardError?
  def produce(stream)
    @block.call(Skyward::API::ByteStream.new(stream))
    nil
  rescue Skyward::API::DisconnectedError
    nil
  rescue StandardError => e
    @report.call(e)
    e
  end

  # @rbs stream: Skyward::API::_Stream
  # @rbs error: StandardError
  # @rbs return: void
  def cut_short(stream, error)
    stream.close(error)
  # Rack's close takes no error, but Falcon's needs it, or the client sees a response cut short as a complete one:
  # https://github.com/socketry/protocol-http/blob/main/lib/protocol/http/body/stream.rb
  rescue ArgumentError
    stream.close
  end
end
