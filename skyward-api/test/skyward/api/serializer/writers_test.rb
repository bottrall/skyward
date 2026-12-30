# frozen_string_literal: true

require 'test_helper'

module WritersFixtures
  User = Skyward.data do
    field :id, :integer, description: "The user's id."
    field :name, nullable(:string), description: 'Their name.'
  end

  Point = Data.define(:x, :at)
end

describe Skyward::API::Serializer::Writers do
  words = Object.new.extend(Skyward::Core::Types::Words)
  types = Skyward::Core::Types
  integer = types.read(:integer)
  string = types.read(:string)
  untyped = types.read(:untyped)
  decimal = types.read(:decimal)
  priority = words.enum(:low, :high)
  user = WritersFixtures::User

  define_method(:writer) { |type| Skyward::API::Serializer::Writers.writer(type) }
  define_method(:write) { |type, value| writer(type).write.call(value) }

  def misfit(at, expected, got) = Skyward::API::Serializer::Writers::Misfit.new(at:, expected:, got:)

  describe '.writer' do
    describe 'a scalar' do
      it 'writes numbers, Strings and booleans as themselves' do
        values = { integer: 42, int32: 7, int16: 1, float: 1.5, string: 'Ship it', uuid: 'an ID', boolean: false }

        assert_equal(values.values, values.map { |name, value| write(types.read(name), value) })
      end

      it 'writes a Date as YYYY-MM-DD' do
        assert_equal '2026-10-18', write(types.read(:date), Date.new(2026, 10, 18))
      end

      it 'writes a DateTime typed Date as its date alone, which iso8601 would write with its time' do
        assert_equal '2026-10-18', write(types.read(:date), DateTime.new(2026, 10, 18, 9, 30))
      end

      it 'writes a Time in UTC, as ISO 8601 with six fractional digits, so it reads back from JSON equal' do
        time = Time.new(2026, 10, 18, 11, 30, Rational(123_456, 1_000_000), '+02:00')

        assert_equal '2026-10-18T09:30:00.123456Z', write(types.read(:time), time)
      end

      it 'writes a BigDecimal as a decimal string, which a client reading doubles keeps whole, with no exponent' do
        written = %w[12.50 100 -0.001 1e30].map { |raw| write(decimal, BigDecimal(raw)) }

        assert_equal ['12.5', '100.0', '-0.001', "1#{'0' * 30}.0"], written
      end

      it 'writes bytes as base64' do
        assert_equal '/wA=', write(types.read(:bytes), "\xFF\x00".b)
      end

      it 'writes json as an object, its values as untyped' do
        assert_equal({ 'tags' => ['low'] }, write(types.read(:json), { 'tags' => [:low] }))
      end

      it 'names each by its RBS type' do
        names = types::CLASSES.keys.map { |name| writer(types.read(name)).name }

        assert_equal types::CLASSES.values, names
      end

      it 'fits only a value of its class' do
        given = { integer: 1.0, float: 1, string: :ship, boolean: nil, date: Time.now, time: Date.today, decimal: 1.5,
                  bytes: 1, json: [] }

        assert_equal([false] * 9, given.map { |name, value| writer(types.read(name)).fits.call(value) })
      end

      it "doesn't fit a Float that isn't finite, which JSON can't write" do
        float = types.read(:float)
        values = [Float::INFINITY, -Float::INFINITY, Float::NAN]

        assert_equal(
          %w[Infinity -Infinity NaN].map { |got| misfit('', 'Float', got) },
          values.map { |value| write(float, value) }
        )
      end

      it "doesn't fit a BigDecimal that isn't finite, which JSON can't write" do
        values = %w[Infinity -Infinity NaN].map { |raw| BigDecimal(raw) }

        assert_equal(
          %w[Infinity -Infinity NaN].map { |got| misfit('', 'BigDecimal', got) },
          values.map { |value| write(decimal, value) }
        )
      end

      it "answers a value that doesn't fit with a misfit naming the type and the value" do
        assert_equal misfit('', 'Integer', 'nil'), write(integer, nil)
      end

      it "names a value that doesn't fit by its class unless it's a scalar, so a message never carries its content" do
        got = ['secret', Object.new, :ship, 1.5, BigDecimal('2.5'), true].map { |value| write(integer, value).got }

        assert_equal ['String', 'Object', ':ship', '1.5', '2.5', 'true'], got
      end
    end

    describe 'untyped' do
      it 'fits anything' do
        assert writer(untyped).fits.call(Object.new)
      end

      it 'writes scalars as themselves, a Symbol as its name, and dates and times as their scalars do' do
        values = [nil, true, 42, 1.5, 'Ship it', :low, Date.new(2026, 10, 18), Time.utc(2026, 10, 18, 9, 30)]
        expected = [nil, true, 42, 1.5, 'Ship it', 'low', '2026-10-18', '2026-10-18T09:30:00.000000Z']

        assert_equal(expected, values.map { |value| write(untyped, value) })
      end

      it 'writes a BigDecimal as its decimal string' do
        assert_equal '12.5', write(untyped, BigDecimal('12.50'))
      end

      it "answers a BigDecimal that isn't finite with a misfit where it was found" do
        assert_equal misfit('.total', 'BigDecimal', 'NaN'), write(untyped, { total: BigDecimal('NaN') })
      end

      it 'writes a Hash and an Array recursively' do
        assert_equal(
          { tags: ['low'], due: { on: '2026-10-18' } },
          write(untyped, { tags: [:low], due: { on: Date.new(2026, 10, 18) } })
        )
      end

      it 'writes anything else through to_h' do
        assert_equal({ x: 1, at: 'low' }, write(untyped, WritersFixtures::Point.new(x: 1, at: :low)))
      end

      it 'answers something without to_h with a misfit where it was found' do
        assert_equal misfit('.todos[1]', 'something with to_h', 'Object'), write(untyped, { todos: [1, Object.new] })
      end
    end

    describe 'an enum' do
      it 'writes a Symbol it lists as its name' do
        assert_equal 'high', write(priority, :high)
      end

      it 'writes a String it lists as itself' do
        assert_equal 'en-NZ', write(words.enum('en-NZ', 'fr'), 'en-NZ')
      end

      it 'writes an Integer it lists as itself' do
        assert_equal 12, write(words.enum(12, 24), 12)
      end

      it "doesn't fit a Symbol it doesn't list, or its name as a String" do
        assert_equal [misfit('', ':low | :high', ':urgent'), misfit('', ':low | :high', 'String')],
                     [write(priority, :urgent), write(priority, 'low')]
      end
    end

    describe 'a nullable type' do
      it 'writes nil as nil, and anything else as its type' do
        assert_equal([nil, 42], [nil, 42].map { |value| write(types::Nullable.new(type: integer), value) })
      end

      it 'fits nil, and what its type fits' do
        nullable = writer(types::Nullable.new(type: integer))

        assert_equal([true, false], [nil, '42'].map { |value| nullable.fits.call(value) })
      end

      it 'is named with a ?, grouping a union or an enum' do
        names = [integer, priority, words.enum(:low), words.any_of(:integer, :string)].map do |type|
          writer(types::Nullable.new(type:)).name
        end

        assert_equal ['Integer?', '(:low | :high)?', '(:low)?', '(Integer | String)?'], names
      end
    end

    describe 'an array' do
      let(:tags) { types::ArrayOf.new(type: priority) }

      it 'writes each item as its type' do
        assert_equal %w[low high], write(tags, %i[low high])
      end

      it "answers an item that doesn't fit with a misfit at its index" do
        assert_equal misfit('[1]', ':low | :high', ':urgent'), write(tags, %i[low urgent])
      end

      it "doesn't fit anything but an Array, and is named Array[T]" do
        assert_equal [false, 'Array[:low | :high]'], [writer(tags).fits.call({}), writer(tags).name]
      end
    end

    describe 'a data class' do
      it 'writes each of its fields' do
        assert_equal({ id: 1, name: nil }, write(types.read(user), user.new(id: 1)))
      end

      it "answers a field whose value doesn't fit with a misfit at the field" do
        assert_equal misfit('.id', 'Integer', 'String'), write(types.read(user), user.new(id: '1'))
      end

      it 'fits only an instance of its class, and is named by it' do
        writer = writer(types.read(user))

        assert_equal [false, 'WritersFixtures::User'], [writer.fits.call({ id: 1 }), writer.name]
      end
    end

    describe 'a partial data class' do
      it 'writes the fields a Hash has, and drops any other key' do
        assert_equal({ name: nil }, write(user.partial, { name: nil, password_hash: 'x' }))
      end

      it "answers a field whose value doesn't fit with a misfit at the field" do
        assert_equal misfit('.id', 'Integer', 'String'), write(user.partial, { id: '1' })
      end

      it 'fits only a Hash' do
        refute writer(user.partial).fits.call(user.new(id: 1))
      end
    end

    describe 'a union' do
      it 'writes a value with the first member it fits' do
        union = words.any_of(user, :json)

        assert_equal [{ id: 1, name: nil }, { 'id' => 'a' }],
                     [write(union, user.new(id: 1)), write(union, { 'id' => 'a' })]
      end

      it 'writes a value with a later array that fits its items' do
        assert_equal %w[a b], write(words.any_of([:integer], [:string]), %w[a b])
      end
    end
  end

  describe '.union' do
    let(:union) { Skyward::API::Serializer::Writers.union([writer(integer), writer(priority)]) }

    it 'fits what any member fits, and is named by its members' do
      assert_equal [true, true, false, 'Integer | :low | :high'],
                   [union.fits.call(1), union.fits.call(:low), union.fits.call('1'), union.name]
    end

    it 'answers a value no member fits with a misfit naming the union' do
      assert_equal misfit('', 'Integer | :low | :high', 'String'), union.write.call('1')
    end

    it 'answers a value only fitting members misfit with the first of their misfits' do
      members = [integer, string].map { |type| writer(types::ArrayOf.new(type:)) }
      arrays = Skyward::API::Serializer::Writers.union(members)

      assert_equal misfit('[0]', 'Integer', ':a'), arrays.write.call([:a])
    end
  end

  describe '.checked' do
    let(:checked) { Skyward::API::Serializer::Writers.checked('Even', lambda(&:even?), ->(value) { value / 2 }) }

    it "answers a value that doesn't fit with a misfit" do
      assert_equal misfit('', 'Even', '3'), checked.write.call(3)
    end

    it 'writes a value that fits' do
      assert_equal 1, checked.write.call(2)
    end
  end

  describe '.unchanged' do
    let(:unchanged) { Skyward::API::Serializer::Writers.unchanged('Even', lambda(&:even?)) }

    it "answers a value that doesn't fit with a misfit" do
      assert_equal misfit('', 'Even', '3'), unchanged.write.call(3)
    end

    it 'writes a value that fits as itself' do
      assert_equal 2, unchanged.write.call(2)
    end
  end

  describe '.within' do
    it "puts the step before a misfit's path" do
      assert_equal misfit('.todos[1].id', 'Integer', 'nil'),
                   Skyward::API::Serializer::Writers.within('.todos', misfit('[1].id', 'Integer', 'nil'))
    end

    it 'answers anything else as given' do
      assert_equal 'Ship it', Skyward::API::Serializer::Writers.within('.title', 'Ship it')
    end
  end
end
