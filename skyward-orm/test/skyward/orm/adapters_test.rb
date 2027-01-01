# frozen_string_literal: true

require 'test_helper'

module AdaptersFixtures
  Adapter = Data.define(:driver)
end

describe Skyward::ORM::Adapters do
  adapters = Skyward::ORM::Adapters
  adapter = AdaptersFixtures::Adapter.new(driver: 'fakedb')
  schemes = { 'fake' => adapter, 'other' => adapter }.freeze
  requirer = ->(_feature) {}

  def refusal(url, schemes, requirer)
    assert_raises(Skyward::Core::BootError) { Skyward::ORM::Adapters.resolve(url, schemes:, requirer:) }.message
  end

  describe '.resolve' do
    it 'refuses a scheme it has no adapter for, naming the ones it has, without the rest of the URL, ' \
       'which can hold a password' do
      assert_equal "Skyward ORM can't connect to a mysql:// URL. It connects to fake://, other:// URLs.",
                   refusal('mysql://user:secret@localhost/todos', schemes, requirer)
    end

    it 'suggests the closest scheme it has for a misspelt one' do
      assert_equal "Skyward ORM can't connect to a fakee:// URL. It connects to fake://, other:// URLs. " \
                   'Did you mean fake://?',
                   refusal('fakee://user:secret@localhost/todos', schemes, requirer)
    end

    it 'refuses a URL with no scheme, without showing it' do
      assert_equal "Skyward ORM can't connect to a URL with no scheme. It connects to fake://, other:// URLs.",
                   refusal('user:secret@todos.db', schemes, requirer)
    end

    it "doesn't show what comes before :// when it isn't a scheme, which can hold a password" do
      assert_equal "Skyward ORM can't connect to a URL with no scheme. It connects to fake://, other:// URLs.",
                   refusal('user:secret@todos.db://x', schemes, requirer)
    end

    it "says to add the driver to the Gemfile when it isn't installed" do
      missing = ->(feature) { raise LoadError, "cannot load such file -- #{feature}" }

      assert_equal 'Skyward ORM needs the fakedb gem to connect to a fake:// URL. ' \
                   'Add `gem "fakedb"` to your Gemfile.',
                   refusal('fake://todos.db', schemes, missing)
    end

    it "picks the adapter by the URL's scheme" do
      picked, = adapters.resolve('fake://todos.db', schemes:, requirer:)

      assert_same adapter, picked
    end

    it "requires only the driver of the adapter it picks, so an app's Gemfile names just the one it uses" do
      required = []
      adapters.resolve('fake://todos.db', schemes:, requirer: ->(feature) { required << feature })

      assert_equal ['fakedb'], required
    end

    it "gives the rest of the URL as the database's location" do
      _, location = adapters.resolve('fake://todos.db', schemes:, requirer:)

      assert_equal 'todos.db', location
    end
  end

  describe '.decode' do
    it "evaluates the adapter's decoding of the column on the value" do
      reading = Class.new { def decoding(_column, value) = "#{value} * 2" }.new

      assert_equal 42, adapters.decode(reading, nil, 21)
    end
  end

  describe '.listed' do
    define_method(:read) do |union, value|
      source = "->(value) { #{adapters.listed(TestDatabase.column(:enum, union:), 'value')} }"
      TablesFixtures::Todo.instance_eval(source, __FILE__, __LINE__).call(value)
    end

    it 'refuses a value the enum lists none of, naming the row class, the column and the value' do
      assert_raises_with_message(
        TypeError,
        'TablesFixtures::Todo.value is :low | :high, but the database holds "urgent"'
      ) { read(%i[low high], 'urgent') }
    end

    it 'refuses a value of another kind than the enum lists' do
      assert_raises_with_message(
        TypeError,
        'TablesFixtures::Todo.value is 12 | 24, but the database holds "12"'
      ) { read([12, 24], '12') }
    end

    it 'reads the Symbol, String or Integer the enum lists' do
      assert_equal [:high, 'large', 24],
                   [read(%i[low high], 'high'), read(%w[small large], 'large'), read([12, 24], 24)]
    end

    it 'reads a whole Float, as JSON can hold, as the Integer the enum lists' do
      assert_same 12, read([12, 24], 12.0)
    end

    it 'reads a Symbol that ends in &, which Ruby would read with the dot after it' do
      assert_equal :&, read(%i[& |], '&')
    end

    it 'reads values that need quoting, frozen' do
      values = ["it's", 'say "hi"', "\#{x}", 'back\\slash', 'ü']
      read = values.map { |value| read(values, value) }

      assert_equal [values, true], [read, read.all?(&:frozen?)]
    end
  end

  describe '.decimal_text' do
    it 'writes the digits without the exponent BigDecimal#to_s writes, so both adapters bind the same text' do
      assert_equal(%w[1.5 2.0 -0.0000001], %w[1.5 2 -1e-7].map { |text| adapters.decimal_text(BigDecimal(text)) })
    end

    it 'writes a negative zero as 0.0, which an = against 0 matches on SQLite' do
      assert_equal '0.0', adapters.decimal_text(BigDecimal('-0'))
    end
  end

  describe '.read_decimal' do
    it "reads neither text that isn't a number nor NaN" do
      assert_equal([nil, nil, nil], ['x', '', 'NaN'].map { |text| adapters.read_decimal(text) })
    end

    it 'reads back every digit decimal_text writes, and Infinity' do
      texts = %w[12345678901234567890.123456789 -0.0000001 Infinity]

      assert_equal(texts, texts.map { |text| adapters.decimal_text(adapters.read_decimal(text)) })
    end
  end

  describe '.read_date' do
    it 'refuses a year BC, which PostgreSQL writes after the date, and a date with a time' do
      ['0044-03-15 BC', '2026-12-31 10:00:00'].each do |text|
        assert_raises(Date::Error) { adapters.read_date(text) }
      end
    end

    it 'refuses an Integer, which a DATE column on SQLite can hold, and nil, which a JSON array can' do
      { 20_261_231 => TypeError, nil => Date::Error }.each do |value, error|
        assert_raises(error) { adapters.read_date(value) }
      end
    end

    it 'reads the other ISO 8601 forms, such as a year of five digits and a date with no hyphens' do
      assert_equal [Date.new(10_000, 1, 1), Date.new(2026, 12, 31)],
                   [adapters.read_date('10000-01-01'), adapters.read_date('20261231')]
    end

    it 'refuses a day its month does not have' do
      assert_raises(Date::Error) { adapters.read_date('2026-02-30') }
    end

    it 'reads a year, month and day' do
      assert_equal [Date.new(2028, 2, 29), Date.new(44, 3, 15)],
                   [adapters.read_date('2028-02-29'), adapters.read_date('0044-03-15')]
    end
  end
end
