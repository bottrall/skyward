# frozen_string_literal: true

class Skyward::API::ByteStream
  # @rbs @stream: Skyward::API::_Stream

  # @rbs stream: Skyward::API::_Stream
  # @rbs return: void
  def initialize(stream)
    @stream = stream
    freeze
  end

  # @rbs chunk: String
  # @rbs return: void
  def write(chunk)
    given = chunk #: top
    case given
    when String then send_now(given)
    else raise ArgumentError, "A stream writes Strings, not #{chunk.inspect}"
    end
  end

  private

  # @rbs chunk: String
  # @rbs return: void
  def send_now(chunk)
    @stream.write(chunk.dup)
    @stream.flush
  # Once the client has gone, Falcon raises whatever error closed the stream, or a class of its own:
  # https://github.com/socketry/protocol-http/blob/main/lib/protocol/http/body/writable.rb
  rescue StandardError
    raise Skyward::API::DisconnectedError, 'The client left before the stream ended'
  end
end
