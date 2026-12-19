# frozen_string_literal: true

require 'minitest'
require 'prism'
require 'rubocop/bottrall/test_paths'

module TestOrder
  extend self

  DESCRIBED_METHOD = /\A(?<kind>[#.])(?<name>.+)\z/

  Test = Data.define(
    :describe, #: Class
    :name, #: String
    :file, #: String
    :line, #: Integer
    :source, #: String
    :method_name, #: Symbol
    :singleton #: bool
  )

  # @rbs options: Hash[Symbol, untyped]
  # @rbs return: void
  def minitest_plugin_init(options)
    Minitest.reporter << Reporter.new(options.fetch(:io), Dir.pwd)
  end

  # @rbs describe: Class
  # @rbs name: String
  # @rbs return: Test?
  def locate(describe, name)
    file, line = describe.instance_method(name).source_location
    source = RuboCop::Bottrall::TestPaths.source_path(file)
    method = describe.ancestors.lazy.filter_map { |ancestor| described_method(ancestor) }.first
    return unless source && method

    Test.new(
      describe:,
      name:,
      file:,
      line:,
      source:,
      method_name: method[:name].to_sym,
      singleton: method[:kind] == '.'
    )
  end

  # @rbs test: Test
  # @rbs point: TracePoint
  # @rbs return: bool
  def traced?(test, point)
    point.path == test.source && point.method_id == test.method_name && point.self.is_a?(Module) == test.singleton
  end

  # @rbs reached: Hash[Test, Array[Integer]]
  # @rbs sources: Hash[String, String]
  # @rbs root: String
  # @rbs return: String
  def report(reached, sources, root)
    programs = sources.transform_values { |code| Prism.parse(code).value }
    reached.group_by { |test, _lines| test.describe }.values.filter_map do |runs|
      first = runs.first.first
      cases = final_cases(programs.fetch(first.source), first.method_name)
      written = runs.map { |test, lines| [test, furthest(lines, cases)] }
                    .sort_by { |test, _line| [test.line, test.name] }
      expected = written.sort_by.with_index { |(_test, line), index| [line, index] }
      message(expected, root) unless expected == written
    end.join
  end

  private

  # @rbs ancestor: Module
  # @rbs return: MatchData?
  def described_method(ancestor)
    DESCRIBED_METHOD.match(ancestor.desc.to_s) if ancestor.respond_to?(:desc)
  end

  # @rbs program: Prism::ProgramNode
  # @rbs name: Symbol
  # @rbs return: Array[Range[Integer]]
  def final_cases(program, name)
    definitions = program.breadth_first_search_all { |node| node.is_a?(Prism::DefNode) && node.name == name }
    definitions.filter_map do |definition|
      statement = final_statement(definition.body)
      next unless statement.is_a?(Prism::CaseNode) || statement.is_a?(Prism::CaseMatchNode)

      statement.location.start_line..statement.location.end_line
    end
  end

  # @rbs body: Prism::Node?
  # @rbs return: Prism::Node?
  def final_statement(body)
    case body
    when Prism::StatementsNode then body.body.last
    when Prism::BeginNode then final_statement(body.statements)
    end
  end

  # @rbs lines: Array[Integer]
  # @rbs cases: Array[Range[Integer]]
  # @rbs return: Integer
  def furthest(lines, cases)
    lines.map { |line| cases.find { |range| range.cover?(line) }&.begin || line }.max
  end

  # @rbs expected: Array[[Test, Integer]]
  # @rbs root: String
  # @rbs return: String
  def message(expected, root)
    test = expected.first.first
    method = "#{test.singleton ? '.' : '#'}#{test.method_name}"
    "#{test.file.delete_prefix("#{root}/")}: order the tests in #{test.describe.name} by the furthest line of " \
      "#{method} in #{test.source.delete_prefix("#{root}/")} each one reaches, refusals and early returns " \
      "first:\n#{expected.map { |run, line| "  line #{line}: #{run.name.sub(/\Atest_\d+_/, '')}\n" }.join}"
  end
end
