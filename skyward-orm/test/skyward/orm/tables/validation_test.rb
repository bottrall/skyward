# frozen_string_literal: true

require 'test_helper'
require_relative '../../../fixtures/tables/tables_fixtures'

describe Skyward::ORM::Tables::Validation do
  fixtures = File.expand_path('../../../fixtures/tables/tables_fixtures.rb', __dir__).delete_prefix("#{Dir.pwd}/")
  source = File.readlines(fixtures, chomp: true)

  def refusal(klass)
    assert_raises(Skyward::Core::BootError) { Skyward::ORM::Tables::Validation.validate(klass) }.message
  end

  define_method(:excerpt) do |declaration, part|
    line = source.index { |text| text.include?(declaration) }.to_i
    text = source.fetch(line).strip
    "    #{fixtures}:#{line + 1}\n    #{text}\n    #{' ' * text.index(part).to_i}#{'^' * part.size}"
  end

  describe '.validate' do
    it 'passes a class whose declarations name its columns' do
      assert_nil Skyward::ORM::Tables::Validation.validate(TablesFixtures::Todo)
    end

    it 'points at nothing for the default primary key, which is declared nowhere, and suggests nothing' do
      assert_equal 'TablesFixtures::Keyless has no column id, which its primary_key names. ' \
                   'Add `field :id`, or fix the name.',
                   refusal(TablesFixtures::Keyless)
    end

    it "names the class and each column a declaration names that it doesn't have" do
      klass = Class.new(Skyward::ORM::Record) do
        primary_key :code
        unique :email
        check :title, Skyward.sql("title <> ''")
        index :list_id, :due_on
        field :code, :untyped, description: 'The code.'
        field :title, :untyped, description: 'The title.'
      end
      expected = [
        "#{klass} has no column email, which its unique names. Add `field :email`, or fix the name.",
        "#{klass} has no column list_id, which its index names. Add `field :list_id`, or fix the name.",
        "#{klass} has no column due_on, which its index names. Add `field :due_on`, or fix the name."
      ]

      assert_equal expected.join("\n"), refusal(klass)
    end

    it "points at each declaration that names a column the class doesn't have, suggesting the closest" do
      explained = lambda do |column, declaration, snippet, part, suggestion = nil|
        ["TablesFixtures::Misspelt has no column #{column}, which its #{declaration} names. " \
         "Add `field :#{column}`, or fix the name.\n\n#{excerpt(snippet, part)}",
         ("Did you mean #{suggestion}?" if suggestion)].compact.join("\n")
      end
      expected = [
        explained.call(:cdoe, :primary_key, 'primary_key :cdoe', ':cdoe', 'code'),
        explained.call(:emial, :unique, 'unique :emial', ':emial', 'email'),
        explained.call(:titel, :check, 'check :titel', ':titel', 'title'),
        explained.call(:lsit_id, :index, 'index :lsit_id', ':lsit_id', 'list_id'),
        explained.call(:due_on, :index, 'index :lsit_id', ':due_on')
      ]

      assert_equal expected.join("\n\n"), refusal(TablesFixtures::Misspelt)
    end

    it "checks a check's column" do
      klass = Class.new(Skyward::ORM::Record) do
        check :title, Skyward.sql("title <> ''")
        field :id, :untyped, description: 'The id.'
      end

      assert_equal "#{klass} has no column title, which its check names. Add `field :title`, or fix the name.",
                   refusal(klass)
    end

    it 'names a column once for each declaration that names it' do
      klass = Class.new(Skyward::ORM::Record) do
        index :done
        index :done
        field :id, :untyped, description: 'The id.'
      end

      assert_equal "#{klass} has no column done, which its index names. Add `field :done`, or fix the name.",
                   refusal(klass)
    end
  end
end
