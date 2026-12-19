# frozen_string_literal: true

require 'stringio'
require 'test_helper'
require 'test_order'
require 'test_order/reporter'
require_relative '../fixtures/test_order/lib/test_order_example'

describe TestOrder::Reporter do
  def fixtures = File.expand_path('../fixtures/test_order', __dir__)

  def spec_name(index, name) = format('test_%<index>04d_%<name>s', index:, name:)

  def describe_class(desc, names = ['adds the prices'])
    tests = names.map.with_index(1) { |name, index| "define_method(#{spec_name(index, name).inspect}) {}" }
    header = ["def self.desc = #{desc.inspect}", "def self.name = #{"TestOrderExample::#{desc}".inspect}"]
    Class.new.tap do |klass|
      klass.class_eval((header + tests).join("\n"), "#{fixtures}/test/test_order_example_test.rb", 1)
    end
  end

  let(:io) { StringIO.new }

  let(:reporter) { TestOrder::Reporter.new(io, fixtures) }

  def report_on(describe, tests)
    tests.each.with_index(1) do |(name, body), index|
      reporter.prerecord(describe, spec_name(index, name))
      body.call
      reporter.record(nil)
    end
    reporter.report
    io.string
  end

  describe '#prerecord' do
    it 'traces nothing for a test it cannot locate' do
      assert_empty report_on(describe_class('totals'), 'adds the prices' => -> { TestOrderExample.total([1]) })
    end
  end

  describe '#report' do
    it 'passes over a test that never reaches its method' do
      assert_empty report_on(describe_class('.total'), 'adds the prices' => -> {})
    end

    it 'prints the order the tests it traced should follow' do
      tests = { 'adds the prices' => -> { TestOrderExample.total([1, 2]) },
                'returns 0 for no prices' => -> { TestOrderExample.total([]) } }

      assert_includes report_on(describe_class('.total', tests.keys), tests),
                      "  line 7: returns 0 for no prices\n  line 9: adds the prices\n"
    end
  end

  describe '#passed?' do
    it 'never fails the run' do
      assert_predicate reporter, :passed?
    end
  end
end
