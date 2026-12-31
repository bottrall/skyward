# frozen_string_literal: true

require 'fileutils'
require 'test_helper'
require 'tmpdir'
require_relative '../fixtures/types/types_fixtures'

describe "Skyward's types" do
  words = Object.new.extend(Skyward::Core::Types::Words)
  let(:directory) { Dir.mktmpdir('skyward-types') }

  after { FileUtils.rm_rf(directory) }

  describe "with the fixture's table" do
    let(:received) { Thread::Queue.new }
    let(:client) do
      app = Skyward.app(logger: nil, docs: true) do |builder|
        builder.mount TypesFixtures::EverythingAPI.new(received:)
      end
      Skyward::API::Test.client(app)
    end
    let(:database) { Skyward.connect(TestDatabase.url, check: false) }

    before do
      changes = Skyward::ORM::Migrations::Diff.changes([TypesFixtures::Everything], database, ->(*) { false })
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
        small: -(2**31),
        tiny: (2**15) - 1,
        ratio: 0.1,
        amount: more_digits_than_a_float,
        title: 'Ünïcode "quoted" ✓',
        token: '0193d1a0-7c3e-7b8a-9f00-2b1c3d4e5f60',
        contents: "\x00\xFF binary".b,
        done: true,
        due_on: Date.new(2028, 2, 29),
        due_at:,
        priority: :high,
        status: "it's done",
        payments_a_year: 26,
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
        statuses: ["it's done", 'on hold'],
        payment_options: [52, 12]
      }

      def round_trip(values)
        id = TypesFixtures::Everything.insert(**values).returning(TypesFixtures::Everything).run!.id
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
          nullable_token: '00000000-0000-0000-0000-000000000000',
          nullable_contents: ''.b,
          nullable_done: false,
          nullable_due_on: Date.new(1970, 1, 1),
          nullable_due_at: Time.new(1999, 12, 31, 23, 59, Rational('59.999999'), '-03:00'),
          nullable_priority: :low,
          nullable_status: 'on hold',
          nullable_payments_a_year: 12,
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
  end

  describe 'types only one gem takes' do
    def takes?
      yield
      true
    rescue ArgumentError
      false
    end

    def gems_taking(type)
      api = takes? { Class.new(Skyward::API) { post '/', body: type, returns: type } }
      orm = takes? { Class.new(Skyward::ORM::Record) { field :value, type, description: 'A value.' } }
      { api:, orm: }.select { |_, takes| takes }.keys
    end

    it 'are unions, data classes and lists of what no column holds, which only the API takes' do
      only_the_api_takes = [
        TypesFixtures::Item,
        TypesFixtures::Item.partial,
        [TypesFixtures::Item],
        [words.nullable(:string)],
        [[:integer]],
        [:json],
        [:uuid],
        words.any_of(:integer, :string)
      ]
      both_take = Skyward::Core::Types::CLASSES.keys + [words.enum(:low), words.enum(12), [:string],
                                                        words.nullable([:integer])]

      assert_equal(
        [[%i[api]], [%i[api orm]]],
        [only_the_api_takes, both_take].map { |types| types.map { |type| gems_taking(type) }.uniq }
      )
    end
  end
end
