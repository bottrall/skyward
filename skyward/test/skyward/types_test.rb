# frozen_string_literal: true

require 'fileutils'
require 'test_helper'
require 'tmpdir'
require_relative '../fixtures/types/types_fixtures'

describe "Skyward's types" do
  signatures = File.expand_path('../fixtures/types/sig', __dir__)

  let(:directory) { Dir.mktmpdir('skyward-types') }

  after { FileUtils.rm_rf(directory) }

  describe "with the fixture's table" do
    let(:received) { Thread::Queue.new }
    let(:client) do
      app = Skyward.app(signatures:, logger: nil, docs: true) do |builder|
        builder.mount TypesFixtures::EverythingAPI.new(received:)
      end
      Skyward::API::Test.client(app)
    end
    let(:database) { Skyward.connect(TestDatabase.url, signatures:, check: false) }

    before do
      changes = Skyward::ORM::Migrations::Diff.changes(
        [TypesFixtures::Everything], database.column_types, database.tables, database.adapter, ->(*) { false }
      )
      script = Skyward::ORM::Migrations::Script.write(changes, database.adapter)
      Skyward::ORM::Migrations::Directory.write(directory, Time.now, 'create_everythings', script)
      Skyward.migrate(File.join(directory, Skyward::ORM::Migrations::Directory::PATH))
    end

    describe 'a row the API returns and takes back' do
      due_at = Time.new(2026, 11, 9, 21, 45, Rational('7.123456'), '+10:30')
      more_digits_than_a_float = BigDecimal('12345678901234567890.123456789')
      needing_quotes_in_a_postgresql_array = ['a,b', 'say "hi"', '{braced}', 'back\\slash', 'NULL']

      values = {
        count: -42,
        ratio: 0.1,
        amount: more_digits_than_a_float,
        title: 'Ünïcode "quoted" ✓',
        done: true,
        due_on: Date.new(2028, 2, 29),
        due_at:,
        priority: :high,
        status: "it's done",
        settings: {
          'retries' => [{ 'delay' => 0.5, 'limit' => 2**64, 'until' => nil, 'on' => false, 'headers' => {} }],
          'ünïcode' => '✓'
        },
        counts: [-42, 2**62],
        ratios: [0.1, -2.5e-8],
        amounts: [more_digits_than_a_float, BigDecimal('-0.5')],
        titles: [*needing_quotes_in_a_postgresql_array, '', 'Ünïcode'],
        flags: [true, false],
        due_ons: [Date.new(2028, 2, 29), Date.new(1970, 1, 1)],
        due_ats: [due_at],
        priorities: %i[high low],
        statuses: ["it's done", 'on hold']
      }

      def round_trip(values)
        id = TypesFixtures::Everything.into(TypesFixtures::Everything).insert!(**values).id
        shown = client.get("/everythings/#{id}")

        assert_equal 200, shown.status, shown.body

        posted = client.post('/everythings', json: shown.json)

        assert_equal 204, posted.status, posted.body

        [received.pop(true), TypesFixtures::Everything.find_by(id:)]
      end

      describe 'with its nullable columns filled' do
        nullables = {
          nullable_count: 0,
          nullable_ratio: -2.5e-8,
          nullable_amount: BigDecimal('-0.000000000000000001'),
          nullable_title: '',
          nullable_done: false,
          nullable_due_on: Date.new(1970, 1, 1),
          nullable_due_at: Time.new(1999, 12, 31, 23, 59, Rational('59.999999'), '-03:00'),
          nullable_priority: :low,
          nullable_status: 'on hold',
          nullable_settings: {},
          nullable_titles: []
        }

        let(:trip) { round_trip(values.merge(nullables)) }

        it 'is the row the database holds' do
          got, row = trip

          assert_equal row, got
        end

        it 'keeps each nullable value' do
          assert_equal nullables, trip.first.to_h.slice(*nullables.keys)
        end
      end

      describe 'with its nullable columns nil' do
        let(:trip) { round_trip(values.merge(done: false)) }

        it 'is the row the database holds' do
          got, row = trip

          assert_equal row, got
        end

        it 'keeps the time and its offset' do
          assert_equal due_at, trip.first.due_at
        end
      end
    end

    describe "the class's OpenAPI component" do
      schema_by_column_type = {
        integer: { type: 'integer' },
        float: { type: 'number' },
        decimal: { type: 'string', format: 'decimal' },
        string: { type: 'string' },
        bool: { type: 'boolean' },
        date: { type: 'string', format: 'date' },
        time: { type: 'string', format: 'date-time' },
        json: { type: 'object', additionalProperties: {} }
      }

      let(:component) { client.get('/openapi.json').json.dig(:components, :schemas, :'TypesFixtures.Everything') }
      let(:columns) { database.column_types.columns(TypesFixtures::Everything) }

      it "agrees with the ORM's columns on each name, type, nullability and union" do
        union = lambda do |column|
          if [column.type, column.element].include?(:string_enum)
            { oneOf: column.union.map { |value| { const: value } } }
          else
            { type: 'string', enum: column.union.map(&:name) }
          end
        end
        expected = columns.to_h do |column|
          type = if column.type == :array
                   { type: 'array', items: schema_by_column_type.fetch(column.element) { union.call(column) } }
                 else
                   schema_by_column_type.fetch(column.type) { union.call(column) }
                 end
          schema = if !column.nullable then type
                   elsif column.union.any? && column.type != :array then { anyOf: [type, { type: 'null' }] }
                   else type.merge(type: [type.fetch(:type), 'null'])
                   end
          [column.name, schema]
        end

        assert_equal expected, component.fetch(:properties)
      end

      it "requires each column that isn't nullable" do
        assert_equal columns.reject(&:nullable).map { |column| column.name.name }, component.fetch(:required)
      end
    end
  end

  describe 'types only one gem reads' do
    types_either_readme_maps = [
      'Integer', 'Float', 'String', 'bool', 'Date', 'Time', ':low | :high',
      'Integer?', 'Float?', 'String?', 'bool?', 'Date?', 'Time?', '(:low | :high)?',
      'BigDecimal', 'Hash[String, untyped]', 'Hash[String, Integer]', 'Array[Integer]',
      '{ id: Integer }', 'TypesFixtures::Item', 'TypesFixtures::Item | TypesFixtures::Tag',
      '"low" | "high"', '("low" | "high")?', 'Array["low" | "high"]', '"draft"', ':low | "high"', '1'
    ]

    gems_reading_types_only_one_reads = {
      'Hash[String, Integer]' => %i[api],
      '{ id: Integer }' => %i[api],
      'TypesFixtures::Item' => %i[api],
      'TypesFixtures::Item | TypesFixtures::Tag' => %i[api],
      ':low | "high"' => %i[api],
      '1' => %i[api]
    }

    def boots?
      yield
      true
    rescue Skyward::Core::BootError
      false
    end

    def gems_reading(type, signatures)
      FileUtils.mkdir_p(signatures)
      File.write(File.join(signatures, 'probes.rbs'), <<~RBS)
        module TypesFixtures
          class ColumnProbe < ::Skyward::ORM::Record
            attr_reader value: #{type}
          end

          class BodyProbe < ::Skyward::API
            def echo: (body: #{type}) -> (#{type})
          end

          class Item
            attr_reader id: Integer
          end

          class Tag
            attr_reader name: String
          end
        end
      RBS
      api = boots? { Skyward.app(signatures:, logger: nil) { |builder| builder.mount TypesFixtures::BodyProbe.new } }
      orm = boots? do
        Skyward.connect('sqlite://:memory:', signatures:, check: false).column_types.columns(TypesFixtures::ColumnProbe)
      end
      { api:, orm: }.select { |_, reads| reads }.keys
    end

    it 'are only the ones listed' do
      read = types_either_readme_maps.each_with_index.to_h do |type, index|
        [type, gems_reading(type, File.join(directory, index.to_s))]
      end

      assert_equal(gems_reading_types_only_one_reads, read.reject { |_, gems| gems == %i[api orm] })
    end
  end
end
