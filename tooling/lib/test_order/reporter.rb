# frozen_string_literal: true

class TestOrder::Reporter
  # @rbs @io: IO
  # @rbs @root: String
  # @rbs @reached: Hash[TestOrder::Test, Array[Integer]]
  # @rbs @trace: TracePoint?

  # @rbs io: IO
  # @rbs root: String
  # @rbs return: void
  def initialize(io, root)
    @io = io
    @root = root
    @reached = {}
  end

  # @rbs return: void
  def start; end

  # @rbs describe: Class
  # @rbs name: String
  # @rbs return: void
  def prerecord(describe, name)
    test = TestOrder.locate(describe, name)
    return unless test

    lines = @reached[test] = []
    @trace = TracePoint.new(:line) { |point| lines << point.lineno if TestOrder.traced?(test, point) }
    @trace.enable
  end

  # @rbs (Minitest::Result _result) -> void
  def record(_result)
    @trace&.disable
    @trace = nil
  end

  # @rbs return: void
  def report
    reached = @reached.reject { |_test, lines| lines.empty? }
    sources = reached.keys.map(&:source).uniq.to_h { |source| [source, File.read(source)] }
    @io.print(TestOrder.report(reached, sources, @root))
  end

  # @rbs return: bool
  def passed? = true
end
