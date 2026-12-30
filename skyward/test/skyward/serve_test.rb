# frozen_string_literal: true

require 'json'
require 'open3'
require 'test_helper'
require 'tmpdir'

describe 'skyward serve' do
  config = <<~RUBY
    require "skyward"
    require_relative "item"
    run ->(_env) { [200, {}, Item.fields.map { |field| field.name.name }] }
  RUBY

  answer_before_and_after_an_edit = <<~RUBY
    require "json"

    module Rack
      class Builder
        attr_reader :app

        def self.parse_file(path) = new.tap { |builder| builder.instance_eval(File.read(path), path, 1) }.app

        def run(app)
          @app = app
        end
      end
    end

    app = Rack::Builder.parse_file(ARGV.fetch(0))
    before = app.call({})
    File.write("item.rb", ARGV.fetch(1))
    sleep Skyward::API::CLI::Serve::Reloader::INTERVAL
    puts JSON.generate([before, app.call({})])
  RUBY

  def item(*columns) = <<~RUBY
    class Item < Skyward::ORM::Record
      table :items
      #{columns.map { |column| "field #{column.inspect}, :integer, description: 'A column.'" }.join("\n  ")}
    end
  RUBY

  it 'reloads a table class loaded without Zeitwerk' do
    Dir.mktmpdir do |directory|
      File.write(File.join(directory, 'config.ru'), config)
      File.write(File.join(directory, 'item.rb'), item(:id, :title))
      output, = Open3.capture2e(
        Gem.ruby,
        '-e',
        answer_before_and_after_an_edit,
        Skyward::API::CLI::Serve::RACKUP,
        item(:id, :done),
        chdir: directory
      )

      assert_equal [[200, {}, %w[id title]], [200, {}, %w[id done]]], JSON.parse(output)
    end
  end
end
