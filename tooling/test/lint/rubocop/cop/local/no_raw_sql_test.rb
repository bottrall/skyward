# frozen_string_literal: true

require 'test_helper'
require 'rubocop'
require_relative '../../../../../../lint/rubocop/cop/local'
require_relative '../../../../../../lint/rubocop/cop/local/no_raw_sql'

describe RuboCop::Cop::Local::NoRawSql do
  def offences(source)
    processed = RuboCop::ProcessedSource.new(source, 3.3, 'app.rb')
    commissioner = RuboCop::Cop::Commissioner.new([RuboCop::Cop::Local::NoRawSql.new])
    commissioner.investigate(processed).offenses.map { |offence| offence.location.source }
  end

  describe 'a require' do
    it 'flags requiring the pg driver' do
      assert_equal ["require 'pg'"], offences("require 'pg'\n")
    end

    it 'flags requiring the sqlite3 driver' do
      assert_equal ["require 'sqlite3'"], offences("require 'sqlite3'\n")
    end

    it 'flags requiring a file inside a driver' do
      assert_equal ["require 'pg/basic_type_map_for_results'"], offences("require 'pg/basic_type_map_for_results'\n")
    end

    it 'passes a library whose name only starts like a driver' do
      assert_empty offences("require 'pgx'\n")
    end

    it 'passes a require with a receiver' do
      assert_empty offences("Kernel.require 'pg'\n")
    end

    it 'passes a require whose library is not a string literal' do
      assert_empty offences("require adapter.driver\n")
    end

    it 'passes a require with no arguments' do
      assert_empty offences("require\n")
    end
  end

  describe 'a constant' do
    it 'flags a driver constant' do
      assert_equal ['PG'], offences("PG.connect(url)\n")
    end

    it 'flags a driver constant written from the top level' do
      assert_equal ['::SQLite3'], offences("::SQLite3::Database.new(path)\n")
    end

    it 'flags the driver constant a nested name starts from' do
      assert_equal ['SQLite3'], offences("SQLite3::Database.new(path)\n")
    end

    it "passes a driver's name nested in another namespace" do
      assert_empty offences("Skyward::PG\n")
    end

    it 'passes a constant that is not a driver' do
      assert_empty offences("Postgres\n")
    end
  end
end
