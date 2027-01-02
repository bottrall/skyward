# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Tables::Values do
  todo = TablesFixtures::Todo

  def column(type, nullable: false, union: [], element: nil)
    Skyward::ORM::Tables::Column.new(name: :value, type:, nullable:, union:, element:)
  end

  def mismatch(column, value) = Skyward::ORM::Tables::Values.mismatch(TablesFixtures::Todo, column, value)

  describe '.mismatch' do
    integer_ranges = { int32: [-2_147_483_648, 2_147_483_647], int16: [-32_768, 32_767] }

    describe 'on a JSON column' do
      it 'refuses any other value, since the databases compare JSON differently' do
        refusal = "#{todo}.value is a Hash[String, untyped] column, which where matches only to nil. " \
                  'Match its contents with an SQL string.'

        assert_equal(
          [refusal] * 4,
          [{}, { 'a' => 1 }, [nil], {}..{}].map { |value| mismatch(column(:json, nullable: true), value) }
        )
      end

      it 'takes nil for a nullable one' do
        assert_nil mismatch(column(:json, nullable: true), nil)
      end

      it "refuses nil for one that isn't nullable" do
        assert_equal "#{todo}.value is Hash[String, untyped], not nil (NilClass)", mismatch(column(:json), nil)
      end
    end

    describe 'on an Array column' do
      it 'refuses any other value, an Array included, since an Array would otherwise mean IN' do
        refusal = "#{todo}.value is an Array column, which where matches only to nil. " \
                  'Match its contents with an SQL string.'

        assert_equal(
          [refusal] * 4,
          [[], ['milk'], 'milk', ['a']..['b']].map do |value|
            mismatch(column(:array, nullable: true, element: :string), value)
          end
        )
      end

      it 'takes nil for a nullable one' do
        assert_nil mismatch(column(:array, nullable: true, element: :string), nil)
      end

      it "refuses nil for one that isn't nullable" do
        assert_equal "#{todo}.value is Array[String], not nil (NilClass)",
                     mismatch(column(:array, element: :string), nil)
      end
    end

    it 'takes a query' do
      query = Skyward::ORM::Query.new(TestDatabase.source(todo), Skyward::ORM::Connection::SESSION)

      assert_nil mismatch(column(:integer), query)
    end

    it 'takes an array whose every element fits' do
      assert_nil mismatch(column(:integer), [1, 2])
    end

    it 'takes a range whose both ends fit' do
      assert_nil mismatch(column(:integer), 1..5)
    end

    it "leaves an open end of a range unchecked, even on a column that isn't nullable" do
      assert_nil mismatch(column(:integer), 1..)
    end

    it "leaves an open start of a range unchecked, even on a column that isn't nullable" do
      assert_nil mismatch(column(:integer), ..5)
    end

    it 'takes nil for a nullable column' do
      assert_nil mismatch(column(:integer, nullable: true), nil)
    end

    it 'takes nil in an array on a nullable column' do
      assert_nil mismatch(column(:integer, nullable: true), [1, nil])
    end

    describe 'on an untyped column' do
      untyped = "#{todo}.value is untyped, which takes any value but a Hash, an expression or a nested Array"

      it 'takes any other value, nil included' do
        assert_nil mismatch(column(:untyped), [1, 'two', :three, nil, Object.new])
      end

      it "refuses a Hash, which the driver can't bind as one value" do
        hash = { id: 1 }

        assert_equal "#{untyped}, not #{hash.inspect} (Hash)", mismatch(column(:untyped), hash)
      end

      it 'refuses a nested array, which the driver would spread across placeholders' do
        assert_equal "#{untyped}, not [2, 3] (Array)", mismatch(column(:untyped), [1, [2, 3]])
      end

      it 'refuses a Hash in an array' do
        hash = { id: 1 }

        assert_equal "#{untyped}, not #{hash.inspect} (Hash)", mismatch(column(:untyped), [hash])
      end

      it 'refuses an Array at an end of a range' do
        assert_equal "#{untyped}, not [5] (Array)", mismatch(column(:untyped), ..[5])
      end
    end

    it 'takes an Integer for a Float column' do
      assert_nil mismatch(column(:float), 1)
    end

    it 'takes Infinity and -Infinity for a Float column' do
      assert_nil mismatch(column(:float), [Float::INFINITY, -Float::INFINITY])
    end

    it 'takes an Integer for a BigDecimal column' do
      assert_nil mismatch(column(:decimal), 1)
    end

    it 'takes Infinity and -Infinity for a BigDecimal column' do
      assert_nil mismatch(column(:decimal), [BigDecimal('Infinity'), BigDecimal('-Infinity')])
    end

    describe 'on a symbol column' do
      let(:priority) { column(:enum, union: %i[low high]) }

      it 'takes one of its own Symbols' do
        assert_nil mismatch(priority, :low)
      end

      it "refuses a Symbol that isn't one of them" do
        assert_equal "#{todo}.value is :low | :high, not :urgent (Symbol)", mismatch(priority, :urgent)
      end

      it 'refuses one of them written as a String' do
        assert_equal "#{todo}.value is :low | :high, not \"low\" (String)", mismatch(priority, 'low')
      end

      it "writes a nullable one's type in parentheses" do
        assert_equal "#{todo}.value is (:low | :high)?, not :urgent (Symbol)",
                     mismatch(column(:enum, nullable: true, union: %i[low high]), :urgent)
      end
    end

    describe 'on a string union column' do
      let(:size) { column(:string_enum, union: %w[small large]) }

      it 'takes one of its own Strings' do
        assert_nil mismatch(size, 'small')
      end

      it "refuses a String that isn't one of them" do
        assert_equal "#{todo}.value is \"small\" | \"large\", not \"huge\" (String)", mismatch(size, 'huge')
      end

      it 'refuses one of them written as a Symbol' do
        assert_equal "#{todo}.value is \"small\" | \"large\", not :small (Symbol)", mismatch(size, :small)
      end

      it "writes a nullable one's type in parentheses" do
        assert_equal "#{todo}.value is (\"small\" | \"large\")?, not \"huge\" (String)",
                     mismatch(column(:string_enum, nullable: true, union: %w[small large]), 'huge')
      end
    end

    describe 'on an integer union column' do
      let(:payments) { column(:integer_enum, union: [12, 24]) }

      it 'takes one of its own Integers' do
        assert_nil mismatch(payments, 12)
      end

      it "refuses an Integer that isn't one of them" do
        assert_equal "#{todo}.value is 12 | 24, not 13 (Integer)", mismatch(payments, 13)
      end

      it 'refuses a Float equal to one of them' do
        assert_equal "#{todo}.value is 12 | 24, not 12.0 (Float)", mismatch(payments, 12.0)
      end
    end

    {
      integer: ['Integer', 1, 1.0],
      float: ['Float', 1.5, '1.5'],
      decimal: ['BigDecimal', BigDecimal('0.1'), 0.1],
      string: ['String', 'Buy milk', :buy_milk],
      boolean: ['bool', false, 0],
      date: ['Date', Date.new(2026, 10, 20), Time.utc(2026, 10, 20)],
      time: ['Time', Time.utc(2026, 10, 18, 9, 30), Date.new(2026, 10, 18)],
      uuid: ['uuid', '0b9d5f2e-7c4a-4e1b-9f3d-2a6c8e0b1d4f', :id],
      bytes: ['bytes', "\xFF\x00".b, 255],
      int32: ['int32', 1, 1.0],
      int16: ['int16', 1, '1']
    }.each do |type, (written, taken, refused)|
      describe "on a #{written} column" do
        it "takes #{taken.inspect}" do
          assert_nil mismatch(column(type), taken)
        end

        it "refuses #{refused.inspect}" do
          assert_equal "#{todo}.value is #{written}, not #{refused.inspect} (#{refused.class})",
                       mismatch(column(type), refused)
        end

        it "writes a nullable one's type with ?" do
          assert_equal "#{todo}.value is #{written}?, not #{refused.inspect} (#{refused.class})",
                       mismatch(column(type, nullable: true), refused)
        end
      end
    end

    it 'takes true for a bool column' do
      assert_nil mismatch(column(:boolean), true)
    end

    it 'takes a uuid in upper case' do
      assert_nil mismatch(column(:uuid), '0B9D5F2E-7C4A-4E1B-9F3D-2A6C8E0B1D4F')
    end

    integer_ranges.each do |type, (least, most)|
      it "takes an #{type} from #{least} to #{most}" do
        assert_nil mismatch(column(type), [least, most])
      end
    end

    it "names an array's element that doesn't fit" do
      assert_equal "#{todo}.value is Integer, not \"2\" (String)", mismatch(column(:integer), [1, '2'])
    end

    it "names a range's end that doesn't fit" do
      assert_equal "#{todo}.value is Integer, not 5.5 (Float)", mismatch(column(:integer), 1..5.5)
    end

    it "refuses nil for a column that isn't nullable" do
      assert_equal "#{todo}.value is Integer, not nil (NilClass)", mismatch(column(:integer), nil)
    end

    it "refuses nil in an array on a column that isn't nullable" do
      assert_equal "#{todo}.value is Integer, not nil (NilClass)", mismatch(column(:integer), [1, nil])
    end

    it 'refuses NaN for a Float column, which SQLite stores as NULL' do
      assert_equal "#{todo}.value is Float, not NaN (Float)", mismatch(column(:float), Float::NAN)
    end

    it 'refuses NaN for a BigDecimal column, which never equals itself' do
      nan = BigDecimal('NaN')

      assert_equal "#{todo}.value is BigDecimal, not #{nan.inspect} (BigDecimal)", mismatch(column(:decimal), nan)
    end

    it 'refuses a DateTime for a Date column, since it encodes with its time and never equals a stored date' do
      date_time = DateTime.new(2026, 10, 20)

      assert_equal "#{todo}.value is Date, not #{date_time.inspect} (DateTime)", mismatch(column(:date), date_time)
    end

    it "refuses a String that isn't a uuid's 8-4-4-4-12 hex digits for a uuid column" do
      refused = %W[nope 0b9d5f2e7c4a4e1b9f3d2a6c8e0b1d4f 0b9d5f2e-7c4a-4e1b-9f3d-2a6c8e0b1d4g
                   0b9d5f2e-7c4a-4e1b-9f3d-2a6c8e0b1d4f\n]

      assert_equal(
        refused.map { |value| "#{todo}.value is uuid, not #{value.inspect} (String)" },
        refused.map { |value| mismatch(column(:uuid), value) }
      )
    end

    integer_ranges.each do |type, (least, most)|
      it "refuses an #{type} outside #{least} to #{most}" do
        assert_equal ["#{todo}.value is #{type}, not #{least - 1} (Integer)",
                      "#{todo}.value is #{type}, not #{most + 1} (Integer)"],
                     [mismatch(column(type), least - 1), mismatch(column(type), most + 1)]
      end
    end
  end

  describe '.write_mismatch' do
    def write_mismatch(column, value) = Skyward::ORM::Tables::Values.write_mismatch(TablesFixtures::Todo, column, value)

    describe 'on a JSON column' do
      json = "#{todo}.value is Hash[String, untyped]"

      it 'takes a Hash with String keys and JSON values at every level' do
        value = {
          'nothing' => nil,
          'flags' => [true, false],
          'numbers' => [1, 2**70, -0.5, 1e300],
          'text' => 'ü',
          'nested' => { 'list' => [{ 'deep' => {} }, []] }
        }

        assert_nil write_mismatch(column(:json), value)
      end

      it "refuses anything but a Hash, writing a nullable one's type with ?" do
        assert_equal ["#{json}, not [] (Array)", "#{json}?, not \"{}\" (String)"],
                     [write_mismatch(column(:json), []), write_mismatch(column(:json, nullable: true), '{}')]
      end

      it "names a key that isn't a String, and where it is" do
        assert_equal ["#{json}, not :status (Symbol) as a key of value",
                      "#{json}, not 1 (Integer) as a key of value[\"meta\"][0]"],
                     [write_mismatch(column(:json), { status: 'pending' }),
                      write_mismatch(column(:json), { 'meta' => [{ 1 => 'one' }] })]
      end

      {
        'a Symbol' => :pending,
        'a Time' => Time.utc(2026, 11, 11),
        'a Date' => Date.new(2026, 11, 11),
        'a Rational' => Rational(1, 3),
        'NaN' => Float::NAN,
        'Infinity' => Float::INFINITY,
        '-Infinity' => -Float::INFINITY
      }.each do |name, refused|
        it "refuses #{name}, which JSON wouldn't read back as it was written, naming the first and where it is" do
          value = { 'ok' => 1, 'events' => [{ 'at' => 1 }, { 'at' => refused, 'then' => :later }] }

          assert_equal "#{json}, not #{refused.inspect} (#{refused.class}) at value[\"events\"][1][\"at\"]",
                       write_mismatch(column(:json), value)
        end
      end

      it 'takes nil for a nullable one' do
        assert_nil write_mismatch(column(:json, nullable: true), nil)
      end

      it "refuses nil for one that isn't nullable" do
        assert_equal "#{json}, not nil (NilClass)", write_mismatch(column(:json), nil)
      end
    end

    describe 'on an Array column' do
      {
        integer: ['Integer', [1, -2**62], 1.5],
        float: ['Float', [1.5, -2], '1.5'],
        decimal: ['BigDecimal', [BigDecimal('0.1'), 2, BigDecimal('Infinity')], 0.1],
        string: ['String', ['milk', ''], :milk],
        boolean: ['bool', [true, false], 0],
        date: ['Date', [Date.new(2026, 11, 11)], Time.utc(2026, 11, 11)],
        time: ['Time', [Time.utc(2026, 11, 11, 9, 30)], Date.new(2026, 11, 11)]
      }.each do |element, (written, taken, refused)|
        it "takes an Array of #{written}, #{taken.map(&:inspect).join(' and ')}" do
          assert_nil write_mismatch(column(:array, element:), taken)
        end

        it "refuses #{refused.inspect} in an Array of #{written}, naming its index" do
          assert_equal "#{todo}.value is Array[#{written}], not #{refused.inspect} (#{refused.class}) at value[1]",
                       write_mismatch(column(:array, element:), [*taken.take(1), refused])
        end
      end

      it "takes an Array of a union's symbols, and refuses a symbol outside it, writing the union" do
        weekdays = column(:array, element: :enum, union: %i[mon tue])

        assert_equal [nil, "#{todo}.value is Array[:mon | :tue], not :sat (Symbol) at value[0]"],
                     [write_mismatch(weekdays, %i[tue mon]), write_mismatch(weekdays, %i[sat])]
      end

      it "takes an Array of a union's strings, and refuses a string outside it, writing the union" do
        sizes = column(:array, element: :string_enum, union: %w[small large])

        assert_equal [nil, "#{todo}.value is Array[\"small\" | \"large\"], not \"huge\" (String) at value[0]"],
                     [write_mismatch(sizes, %w[large small]), write_mismatch(sizes, %w[huge])]
      end

      it 'takes an empty Array' do
        assert_nil write_mismatch(column(:array, element: :string), [])
      end

      it "refuses anything but an Array, writing a nullable one's type with ?" do
        assert_equal ["#{todo}.value is Array[String], not \"milk\" (String)",
                      "#{todo}.value is Array[String]?, not \"a\"..\"b\" (Range)"],
                     [write_mismatch(column(:array, element: :string), 'milk'),
                      write_mismatch(column(:array, nullable: true, element: :string), 'a'..'b')]
      end

      it 'refuses a nil item, even in a nullable one' do
        assert_equal "#{todo}.value is Array[String]?, not nil (NilClass) at value[2]",
                     write_mismatch(column(:array, nullable: true, element: :string), ['a', 'b', nil])
      end

      it "names the first item that doesn't fit" do
        assert_equal "#{todo}.value is Array[Integer], not \"2\" (String) at value[1]",
                     write_mismatch(column(:array, element: :integer), [1, '2', :three])
      end

      it "refuses Infinity, -Infinity and NaN in an Array of Float, since SQLite's JSON has none" do
        assert_equal(
          [Float::INFINITY, -Float::INFINITY, Float::NAN].map do |refused|
            "#{todo}.value is Array[Float], not #{refused} (Float) at value[0]"
          end,
          [Float::INFINITY, -Float::INFINITY, Float::NAN].map do |refused|
            write_mismatch(column(:array, element: :float), [refused])
          end
        )
      end

      it 'takes nil for a nullable one' do
        assert_nil write_mismatch(column(:array, nullable: true, element: :string), nil)
      end

      it "refuses nil for one that isn't nullable" do
        assert_equal "#{todo}.value is Array[String], not nil (NilClass)",
                     write_mismatch(column(:array, element: :string), nil)
      end
    end

    it "takes one value its column's type takes" do
      assert_nil write_mismatch(column(:string), 'Buy milk')
    end

    it "checks it as the type does, refusing nil for a column that isn't nullable" do
      assert_equal "#{todo}.value is String, not nil (NilClass)", write_mismatch(column(:string), nil)
    end

    it 'refuses an Array, whose elements the type would take' do
      assert_equal "#{todo}.value is String, not [\"c\"] (Array)", write_mismatch(column(:string), ['c'])
    end

    it 'refuses an empty Array' do
      assert_equal "#{todo}.value is String, not [] (Array)", write_mismatch(column(:string), [])
    end

    it 'refuses a Range, whose ends the type would take' do
      assert_equal "#{todo}.value is String, not \"x\"..\"y\" (Range)", write_mismatch(column(:string), 'x'..'y')
    end

    it "refuses a value its column can't hold" do
      assert_equal "#{todo}.value is int16, not 32768 (Integer)", write_mismatch(column(:int16), 32_768)
    end

    describe 'on an untyped column' do
      untyped = "#{todo}.value is untyped, which takes any one value but an Array, a Hash, an expression or a Range"

      it 'takes any other value, nil included' do
        assert_nil write_mismatch(column(:untyped), nil)
      end

      it 'refuses an Array, which the driver would spread across placeholders' do
        assert_equal "#{untyped}, not [] (Array)", write_mismatch(column(:untyped), [])
      end

      it 'refuses an expression' do
        expression = Skyward.fragment('now()')

        assert_equal "#{untyped}, not #{expression.inspect} (Skyward::ORM::Expression)",
                     write_mismatch(column(:untyped), expression)
      end

      it 'refuses a Hash' do
        hash = { id: 1 }

        assert_equal "#{untyped}, not #{hash.inspect} (Hash)", write_mismatch(column(:untyped), hash)
      end

      it "refuses a Range, which the driver can't bind" do
        assert_equal "#{untyped}, not 1..2 (Range)", write_mismatch(column(:untyped), 1..2)
      end
    end
  end

  describe '.uncomparable' do
    it 'is nothing for single values, in an Array or a Range or alone' do
      assert_equal([nil, nil, nil], [1, [1, nil], 1..].map { |value| Skyward::ORM::Tables::Values.uncomparable(value) })
    end

    it 'refuses an expression in an Array or at the end of a Range' do
      title = TablesFixtures::Todo[:title]
      refused = "An expression compares with single values, not #{title.inspect} (Skyward::ORM::Expression)"

      assert_equal(
        [refused, refused],
        [['milk', title], title..].map do |value|
          Skyward::ORM::Tables::Values.uncomparable(value)
        end
      )
    end

    it 'names the first Array or Hash in the value' do
      assert_equal(
        ['An expression compares with single values, not [1] (Array)',
         'An expression compares with single values, not {} (Hash)'],
        [[2, [1]], {}].map { |value| Skyward::ORM::Tables::Values.uncomparable(value) }
      )
    end
  end

  describe '.unbindable' do
    it 'says what kind of value a ? can\'t bind' do
      query = Skyward::ORM::Query.new(TestDatabase.source(todo), Skyward::ORM::Connection::SESSION)

      assert_equal(
        ['an Array', 'a Hash', 'an expression', 'an expression', nil],
        [[], {}, Skyward.fragment('1'), query, 1].map { |value| Skyward::ORM::Tables::Values.unbindable(value) }
      )
    end
  end

  describe '.candidates' do
    it "is an Array's items, a range's ends, or the value alone" do
      assert_equal(
        [[1, nil], [1], [5]],
        [[1, nil], 1.., 5].map { |value| Skyward::ORM::Tables::Values.candidates(value) }
      )
    end
  end
end
