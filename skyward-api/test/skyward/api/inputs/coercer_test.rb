# frozen_string_literal: true

require 'test_helper'

module CoercerFixtures
  Todo = Skyward.data do
    field :title, :string, description: 'What needs doing.', length: 1..20
    field :done, nullable(:boolean), description: "Whether it's done."
    field :priority, enum(:low, :high), description: 'How soon it matters.', default: :low
  end

  Text = Skyward.data { field :title, :string, description: 'What needs doing.' }

  class CountingTodo
    attr_reader :built

    def initialize
      @built = []
    end

    def name = 'CountingTodo'

    def fields = Text.fields

    def new(title:)
      @built << title
      Text.new(title:)
    end
  end
end

describe Skyward::API::Inputs::Coercer do
  words = Object.new.extend(Skyward::Core::Types::Words)
  types = Skyward::Core::Types

  integer = types.read(:integer)
  float = types.read(:float)
  string = types.read(:string)
  boolean = types.read(:boolean)
  date = types.read(:date)
  time = types.read(:time)
  decimal = types.read(:decimal)
  priority = words.enum(:low, :normal, :high)

  def data(**fields)
    Skyward::Core::Types::Named.new(
      klass: Skyward.data { fields.each { |name, type| field name, type, description: 'A field.' } }
    )
  end

  def coerce(type, raw, strings: false) = Skyward::API::Inputs::Coercer.compile(type, strings:).call(raw, 'body')

  def ok(value) = Skyward::API::Inputs::Coercer::Ok.new(value:)

  def invalid(*errors)
    Skyward::API::Inputs::Coercer::Invalid.new(
      errors: errors.map { |at, message| Skyward::API::Inputs::Coercer::Error.new(at:, message:) }
    )
  end

  def mismatch(message) = invalid(['body', message])

  def cpu_seconds
    start = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
    yield
    Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - start
  end

  describe '.compile' do
    describe 'Integer' do
      it 'accepts an Integer' do
        assert_equal ok(42), coerce(integer, 42)
      end

      it 'parses a String of digits from a path or query' do
        assert_equal ok(-42), coerce(integer, '-42', strings: true)
      end

      it "refuses a String that isn't only digits" do
        assert_equal mismatch('expected Integer, got "4.0"'), coerce(integer, '4.0', strings: true)
      end

      it 'refuses a String in a body' do
        assert_equal mismatch('expected Integer, got "42"'), coerce(integer, '42')
      end

      it 'refuses a Float' do
        assert_equal mismatch('expected Integer, got 4.0'), coerce(integer, 4.0)
      end

      it "refuses bytes that aren't UTF-8, which Regexp#match? raises on" do
        assert_equal mismatch("expected Integer, got \"1\u{FFFD}\""), coerce(integer, "1\xE9", strings: true)
      end
    end

    describe 'Float' do
      it 'accepts an Integer as a Float' do
        assert_equal ok(2.0), coerce(float, 2)
      end

      it 'accepts a Float' do
        assert_equal ok(2.5), coerce(float, 2.5)
      end

      it 'parses a String from a path or query with Float()' do
        assert_equal ok(2500.0), coerce(float, '2.5e3', strings: true)
      end

      it "refuses a String Float() can't parse" do
        assert_equal mismatch('expected Float, got "lots"'), coerce(float, 'lots', strings: true)
      end

      it 'refuses a String in a body' do
        assert_equal mismatch('expected Float, got "2.5"'), coerce(float, '2.5')
      end

      it 'refuses a value that is neither a number nor a String' do
        assert_equal mismatch('expected Float, got true'), coerce(float, true)
      end

      it 'refuses a number too large to be finite' do
        assert_equal mismatch('expected Float, got "1e400"'), coerce(float, '1e400', strings: true)
      end

      it 'writes an infinite number, which JSON.generate refuses by default, in its message' do
        assert_equal mismatch('expected Float, got Infinity'), coerce(float, Float::INFINITY)
      end
    end

    describe 'a boolean' do
      it 'accepts false' do
        assert_equal ok(false), coerce(boolean, false)
      end

      it 'parses true, false, 1 and 0 from a path or query' do
        assert_equal ok([true, false, true, false]),
                     coerce(types::ArrayOf.new(type: boolean), %w[true false 1 0], strings: true)
      end

      it 'refuses any other String from a path or query' do
        assert_equal mismatch('expected bool, got "yes"'), coerce(boolean, 'yes', strings: true)
      end

      it 'refuses a String in a body' do
        assert_equal mismatch('expected bool, got "true"'), coerce(boolean, 'true')
      end

      it 'refuses a value that is neither a boolean nor a String' do
        assert_equal mismatch('expected bool, got 1'), coerce(boolean, 1)
      end
    end

    describe 'String' do
      it 'accepts a String' do
        assert_equal ok('Ship it'), coerce(string, 'Ship it')
      end

      it 'refuses a number' do
        assert_equal mismatch('expected String, got 1'), coerce(string, 1)
      end

      it 'refuses a query key given more than once' do
        assert_equal mismatch('expected String, got ["a","b"]'), coerce(string, %w[a b], strings: true)
      end
    end

    describe 'Date' do
      it 'parses YYYY-MM-DD' do
        assert_equal ok(Date.new(2026, 2, 28)), coerce(date, '2026-02-28')
      end

      it 'refuses anything but a String' do
        assert_equal mismatch('expected Date (YYYY-MM-DD), got 20260228'), coerce(date, 20_260_228)
      end

      it 'refuses another format' do
        assert_equal mismatch('expected Date (YYYY-MM-DD), got "next tuesday"'), coerce(date, 'next tuesday')
      end

      it "refuses a day that doesn't exist" do
        assert_equal mismatch('expected Date (YYYY-MM-DD), got "2026-02-30"'), coerce(date, '2026-02-30')
      end

      it "refuses bytes that aren't UTF-8, which Regexp#match raises on" do
        assert_equal mismatch("expected Date (YYYY-MM-DD), got \"2026-02-2\u{FFFD}\""), coerce(date, "2026-02-2\xE9")
      end
    end

    describe 'Time' do
      it 'parses ISO 8601 in UTC' do
        assert_equal ok(Time.utc(2026, 10, 18, 9, 30)), coerce(time, '2026-10-18T09:30:00Z')
      end

      it 'parses a fraction of a second and an offset' do
        expected = Time.new(2026, 10, 18, 9, 30, Rational('7.125'), '-05:30')

        assert_equal ok(expected), coerce(time, '2026-10-18T09:30:07.125-05:30')
      end

      it 'cuts a fraction to nanoseconds, which bounds what converting it costs' do
        expected = Time.utc(2026, 10, 18, 9, 30, Rational(7_123_456_789, 10**9))

        assert_equal ok(expected), coerce(time, '2026-10-18T09:30:07.1234567891234Z')
      end

      it 'keeps the offset' do
        assert_equal 19_800, coerce(time, '2026-10-18T09:30:00+05:30').value.utc_offset
      end

      it 'refuses anything but a String' do
        assert_equal mismatch('expected Time (ISO 8601), got 1'), coerce(time, 1)
      end

      it 'refuses a time without seconds' do
        assert_equal mismatch('expected Time (ISO 8601), got "2026-10-18T09:30Z"'), coerce(time, '2026-10-18T09:30Z')
      end

      it 'refuses a time without a zone' do
        assert_equal mismatch('expected Time (ISO 8601), got "2026-10-18T09:30:00"'),
                     coerce(time, '2026-10-18T09:30:00')
      end

      it "refuses an hour that doesn't exist" do
        assert_equal mismatch('expected Time (ISO 8601), got "2026-10-18T24:00:00Z"'),
                     coerce(time, '2026-10-18T24:00:00Z')
      end

      it "refuses a day that doesn't exist" do
        assert_equal mismatch('expected Time (ISO 8601), got "2026-02-30T09:30:00Z"'),
                     coerce(time, '2026-02-30T09:30:00Z')
      end

      it "refuses bytes that aren't UTF-8, which Regexp#match raises on" do
        assert_equal mismatch("expected Time (ISO 8601), got \"2026-10-18T09:30:00\u{FFFD}\""),
                     coerce(time, "2026-10-18T09:30:00\xE9")
      end
    end

    describe 'BigDecimal' do
      expected = 'expected BigDecimal (a decimal string, such as "12.50")'

      it 'parses a decimal string as a BigDecimal, the same in a path, a query and a body' do
        raws = %w[12.50 -3 0.001]
        parsed = [true, false].flat_map { |strings| raws.map { |raw| coerce(decimal, raw, strings:).value } }

        assert_equal(
          [[BigDecimal, '12.5'], [BigDecimal, '-3.0'], [BigDecimal, '0.001']] * 2,
          parsed.map { |value| [value.class, value.to_s('F')] }
        )
      end

      it 'refuses a JSON number, which JSON.parse has already made a Float that may have lost digits' do
        assert_equal mismatch("#{expected}, got 12.5"), coerce(decimal, 12.5)
      end

      it 'refuses an exponent, which can stand for a billion digits, NaN, Infinity and an empty string' do
        refused = ['1e3', 'NaN', 'Infinity', ''].map { |raw| coerce(decimal, raw, strings: true) }

        assert_equal(['"1e3"', '"NaN"', '"Infinity"', '""'].map { |got| mismatch("#{expected}, got #{got}") }, refused)
      end

      it 'refuses a sign other than a leading -, a space, and a point without digits on both sides' do
        refused = ['+1', '- 1', '.5', '1.', ' 1'].map { |raw| coerce(decimal, raw).class }

        assert_equal [Skyward::API::Inputs::Coercer::Invalid] * 5, refused
      end

      it "refuses bytes that aren't UTF-8, which Regexp#match? raises on" do
        assert_equal mismatch("#{expected}, got \"1\u{FFFD}\""), coerce(decimal, "1\xE9", strings: true)
      end

      it 'is named BigDecimal inside another type' do
        assert_equal mismatch('expected Array[BigDecimal], got "1"'), coerce(types::ArrayOf.new(type: decimal), '1')
      end
    end

    describe 'a UUID' do
      uuid = types.read(:uuid)

      it 'accepts a UUID in either case' do
        ids = %w[0199d1c5-9f0b-7a1e-8c57-0a1b2c3d4e5f 0199D1C5-9F0B-7A1E-8C57-0A1B2C3D4E5F]

        assert_equal(ids.map { |id| ok(id) }, ids.map { |id| coerce(uuid, id) })
      end

      it 'refuses any other String' do
        assert_equal mismatch('expected String (a UUID), got "42"'), coerce(uuid, '42')
      end

      it 'refuses anything but a String' do
        assert_equal mismatch('expected String (a UUID), got 42'), coerce(uuid, 42)
      end
    end

    describe 'bytes' do
      bytes = types.read(:bytes)

      it 'decodes base64' do
        assert_equal ok("\xFF\x00".b), coerce(bytes, '/wA=')
      end

      it "refuses a String that isn't base64" do
        assert_equal mismatch('expected String (base64), got "/wA"'), coerce(bytes, '/wA')
      end

      it 'refuses anything but a String' do
        assert_equal mismatch('expected String (base64), got 1'), coerce(bytes, 1)
      end
    end

    { int32: [-2_147_483_648, 2_147_483_647], int16: [-32_768, 32_767] }.each do |name, (smallest, largest)|
      describe name.to_s do
        sized = types.read(name)

        it 'accepts the smallest and the largest it holds' do
          assert_equal [ok(smallest), ok(largest)],
                       [coerce(sized, smallest), coerce(sized, largest.to_s, strings: true)]
        end

        it 'refuses a larger number' do
          assert_equal mismatch("expected Integer (#{smallest} to #{largest}), got #{largest + 1}"),
                       coerce(sized, largest + 1)
        end

        it 'refuses anything but a number' do
          assert_equal mismatch("expected Integer (#{smallest} to #{largest}), got null"), coerce(sized, nil)
        end
      end
    end

    describe 'json' do
      json = types.read(:json)

      it 'takes an object as it is, with String keys at every level' do
        settings = { 'theme' => { 'dark' => true }, 'tags' => [{ 'id' => 1 }] }

        assert_equal ok(settings), coerce(json, settings)
      end

      it 'refuses anything but an object' do
        assert_equal mismatch('expected Hash[String, untyped], got []'), coerce(json, [])
      end
    end

    describe 'untyped' do
      it "takes the last value of a query key given more than once, as Rack's params do" do
        assert_equal ok('2'), coerce(types.read(:untyped), %w[1 2], strings: true)
      end

      it 'takes a path or query String as it is' do
        assert_equal ok('1'), coerce(types.read(:untyped), '1', strings: true)
      end

      it 'takes any value as it is' do
        assert_equal ok([{ 'theme' => nil }]), coerce(types.read(:untyped), [{ 'theme' => nil }])
      end
    end

    describe 'an enum' do
      describe 'of Integers' do
        payments = words.enum(12, 24, 26, 52)

        it 'takes an Integer it lists' do
          assert_equal ok(12), coerce(payments, 12)
        end

        it 'refuses any other Integer' do
          assert_equal mismatch('expected 12 | 24 | 26 | 52, got 13'), coerce(payments, 13)
        end

        it 'refuses a String in a body, and takes it in a path or query' do
          assert_equal [mismatch('expected 12 | 24 | 26 | 52, got "12"'), ok(12)],
                       [coerce(payments, '12'), coerce(payments, '12', strings: true)]
        end
      end

      it "takes a Symbol's name and gives the Symbol" do
        assert_equal ok(:low), coerce(priority, 'low')
      end

      it 'takes a String as the String' do
        assert_equal ok('en-NZ'), coerce(words.enum('en-NZ', 'fr'), 'en-NZ')
      end

      it 'refuses any other String' do
        assert_equal mismatch('expected :low | :normal | :high, got "urgent"'), coerce(priority, 'urgent')
      end

      it "refuses what isn't a String" do
        assert_equal mismatch('expected :low | :normal | :high, got 1'), coerce(priority, 1)
      end
    end

    describe 'a nullable type' do
      it 'accepts null' do
        assert_equal ok(nil), coerce(types::Nullable.new(type: integer), nil)
      end

      it 'coerces anything else as the type' do
        assert_equal ok(1), coerce(types::Nullable.new(type: integer), '1', strings: true)
      end
    end

    describe 'an Array' do
      let(:integers) { types::ArrayOf.new(type: integer) }
      let(:max) { Skyward::API::Inputs::Coercer::MAX_ERRORS }

      it 'coerces each item' do
        assert_equal ok([1, 2]), coerce(integers, %w[1 2], strings: true)
      end

      it 'takes one value from a path or query as a one-item array' do
        assert_equal ok([1]), coerce(integers, '1', strings: true)
      end

      it 'refuses one value in a body' do
        assert_equal mismatch('expected Array[Integer], got "1"'), coerce(integers, '1')
      end

      it 'refuses anything else' do
        assert_equal mismatch('expected Array[Integer], got 1'), coerce(integers, 1)
      end

      it "reports every item that doesn't fit, at its index" do
        expected = invalid(['body[1]', 'expected Integer, got "x"'], ['body[2]', 'expected Integer, got null'])

        assert_equal expected, coerce(integers, [1, 'x', nil])
      end

      it 'reports no more than MAX_ERRORS items' do
        assert_equal max, coerce(integers, Array.new(max + 1)).errors.size
      end

      it 'costs time linear in its length, which copying the results for each item would make quadratic' do
        body = Array.new(100_000, 1)

        assert_operator cpu_seconds { coerce(integers, body) }, :<, 1.0
      end

      it "doesn't coerce the items after MAX_ERRORS problems" do
        counted = CoercerFixtures::CountingTodo.new
        todos = types::ArrayOf.new(type: types::Named.new(klass: counted))
        coerce(todos, [*Array.new(max, 1), { 'title' => 'late' }])

        assert_empty counted.built
      end
    end

    describe 'a data class' do
      todo = types.read(CoercerFixtures::Todo)

      it 'builds it from its fields, ignoring any other key' do
        assert_equal ok(CoercerFixtures::Todo.new(title: 'Ship it', done: true, priority: :high)),
                     coerce(todo, { 'title' => 'Ship it', 'done' => true, 'priority' => 'high', 'x' => 1 })
      end

      it 'gives an absent field its default, or nil when it may be null' do
        assert_equal ok(CoercerFixtures::Todo.new(title: 'Ship it', done: nil, priority: :low)),
                     coerce(todo, { 'title' => 'Ship it' })
      end

      it 'refuses null for a field with a default' do
        assert_equal invalid(['body.priority', 'expected :low | :high, got null']),
                     coerce(todo, { 'title' => 'Ship it', 'priority' => nil })
      end

      it "refuses a value of another type before it checks a field's limits" do
        assert_equal invalid(['body.title', 'expected String, got 1']), coerce(todo, { 'title' => 1 })
      end

      it "refuses a value outside a field's limits" do
        assert_equal invalid(['body.title', 'expected a length of 1 to 20, got 0']), coerce(todo, { 'title' => '' })
      end

      it "refuses anything but an object, by the class's name" do
        assert_equal mismatch('expected CoercerFixtures::Todo, got "Ship it"'), coerce(todo, 'Ship it')
      end

      it "reports every field that doesn't fit, at its name" do
        assert_equal invalid(['body.title', 'is required'], ['body.done', 'expected bool, got "yes"']),
                     coerce(todo, { 'done' => 'yes' })
      end

      it "doesn't coerce the fields after MAX_ERRORS problems" do
        counted = CoercerFixtures::CountingTodo.new
        numbers = Array.new(Skyward::API::Inputs::Coercer::MAX_ERRORS) { |index| [:"f#{index}", integer] }.to_h
        coerce(data(**numbers, todo: types::Named.new(klass: counted)), { 'todo' => { 'title' => 'late' } })

        assert_empty counted.built
      end
    end

    describe 'a partial data class' do
      partial = CoercerFixtures::Todo.partial

      it 'gives a Hash of only the fields sent, null among them' do
        assert_equal [ok({}), ok({ title: 'Ship it', done: nil })],
                     [coerce(partial, {}), coerce(partial, { 'title' => 'Ship it', 'done' => nil, 'x' => 1 })]
      end

      it "refuses a value outside a field's limits, and null for a field that may not be null" do
        assert_equal(
          invalid(
            ['body.title', 'expected a length of 1 to 20, got 0'],
            ['body.priority', 'expected :low | :high, got null']
          ),
          coerce(partial, { 'title' => '', 'priority' => nil })
        )
      end

      it "refuses anything but an object, by the class's name" do
        assert_equal mismatch('expected CoercerFixtures::Todo, got []'), coerce(partial, [])
      end
    end

    describe 'a union' do
      let(:union) { types::Union.new(types: [integer, string]) }

      it 'takes the first member that fits' do
        assert_equal ok(1), coerce(union, '1', strings: true)
      end

      it "takes a later member when an earlier one doesn't fit" do
        assert_equal ok('one'), coerce(union, 'one', strings: true)
      end

      it 'refuses what no member fits, naming them all' do
        assert_equal mismatch('expected Integer | String, got true'), coerce(union, true)
      end

      it 'stops coercing a member at its first problem' do
        counted = CoercerFixtures::CountingTodo.new
        todos = types::ArrayOf.new(type: types::Named.new(klass: counted))
        coerce(types::Union.new(types: [todos, string]), [1, { 'title' => 'late' }])

        assert_empty counted.built
      end

      it "stops coercing a member's fields at its first problem" do
        counted = CoercerFixtures::CountingTodo.new
        note = data(text: string, todo: types::Named.new(klass: counted))
        coerce(types::Union.new(types: [note, string]), { 'todo' => { 'title' => 'late' } })

        assert_empty counted.built
      end

      it 'reports the same value at each place no member fits it' do
        expected = invalid(
          ['body[0]', 'expected Integer | String, got true'],
          ['body[1]', 'expected Integer | String, got true']
        )

        assert_equal expected, coerce(types::ArrayOf.new(type: union), [true, true])
      end

      it 'coerces a value once for members that hold equal unions' do
        counted = CoercerFixtures::CountingTodo.new
        members = %i[due page].map do |name|
          data(todo: types::Union.new(types: [types::Named.new(klass: counted), string]), name => integer)
        end
        result = coerce(types::Union.new(types: members), { 'todo' => { 'title' => 'Ship it' }, 'page' => 2 })

        assert_equal [['Ship it'], 'Ship it', 2], [counted.built, result.value.todo.title, result.value.page]
      end

      it 'costs no more for an Array of a union the deeper it nests' do
        nested = 99.times.reduce(integer) do |inner, _|
          types::Union.new(types: [types::ArrayOf.new(type: inner), string])
        end
        coercer = Skyward::API::Inputs::Coercer.compile(types::ArrayOf.new(type: nested), strings: false)
        body = 99.times.reduce(Array.new(100_000, 'x')) { |inner, _| [inner] }

        assert_operator cpu_seconds { coercer.call(body, 'body') }, :<, 0.05
      end

      it 'costs no more for overlapping data classes the deeper they nest' do
        names = %i[b c]
        nested = 15.times.reduce(integer) do |inner, _|
          types::Union.new(types: names.map { |name| data(a: inner, name => integer) })
        end
        coercer = Skyward::API::Inputs::Coercer.compile(nested, strings: false)
        body = 15.times.reduce('x') { |inner, _| { 'a' => inner } }

        assert_operator cpu_seconds { coercer.call(body, 'body') }, :<, 0.1
      end

      it 'costs no more for overlapping Arrays the deeper they nest' do
        nested = 15.times.reduce(integer) do |inner, _|
          either = types::Union.new(types: [inner, string])
          types::Union.new(types: [types::ArrayOf.new(type: inner), types::ArrayOf.new(type: either)])
        end
        coercer = Skyward::API::Inputs::Coercer.compile(nested, strings: false)
        body = 15.times.reduce(1.5) { |inner, _| [inner] }

        assert_operator cpu_seconds { coercer.call(body, 'body') }, :<, 0.1
      end
    end

    describe 'messages' do
      it 'write a Date or Time inside another type without its format' do
        dates = types::ArrayOf.new(type: types::Union.new(types: [date, time]))

        assert_equal mismatch('expected Array[Date | Time], got 1'), coerce(dates, 1)
      end

      it 'write a type of MAX_SHOWN characters in full' do
        long = 'a' * (Skyward::API::Inputs::Coercer::MAX_SHOWN - 2)

        assert_equal mismatch("expected \"#{long}\", got 1"), coerce(words.enum(long), 1)
      end

      it 'cut a longer type to MAX_SHOWN characters in every message, so a 422 stays proportional to its body' do
        long = 'a' * (Skyward::API::Inputs::Coercer::MAX_SHOWN - 1)
        max = Skyward::API::Inputs::Coercer::MAX_ERRORS
        messages = coerce(types.read([words.enum(long)]), Array.new(max, 1)).errors.map(&:message)

        assert_equal ["expected \"#{long.chop}…, got 1"] * max, messages
      end

      it "write bytes that aren't UTF-8, which JSON.generate raises on, as replacement characters" do
        assert_equal mismatch("expected Integer, got \"caf\u{FFFD}\""), coerce(integer, "caf\xE9", strings: true)
      end

      it "write a value nested past JSON.generate's default limit" do
        nested = Array.new(100).reduce([]) { |inner, _| [inner] }

        assert_instance_of Skyward::API::Inputs::Coercer::Invalid, coerce(string, nested)
      end
    end
  end

  describe '.absent' do
    define_method(:absent) { |type, default| Skyward::API::Inputs::Coercer.absent(type, default, 'query.limit') }

    it 'says a type with no default is required' do
      assert_equal invalid(['query.limit', 'is required']), absent(integer, nil)
    end

    it 'gives the default, even false' do
      assert_equal [ok(50), ok(false)], [absent(integer, 50), absent(boolean, false)]
    end

    it 'gives nil for a nullable type' do
      assert_equal ok(nil), absent(types::Nullable.new(type: integer), nil)
    end
  end

  describe '.combine' do
    it 'gives every error when any value is invalid' do
      results = { id: invalid(['path.id', 'a']), done: ok(nil), limit: invalid(['query.limit', 'b']) }

      assert_equal invalid(['path.id', 'a'], ['query.limit', 'b']), Skyward::API::Inputs::Coercer.combine(results)
    end

    it 'gives each value by its name' do
      assert_equal ok({ id: 1, done: nil }), Skyward::API::Inputs::Coercer.combine({ id: ok(1), done: ok(nil) })
    end
  end
end
