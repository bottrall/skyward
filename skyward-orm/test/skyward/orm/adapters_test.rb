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
end
