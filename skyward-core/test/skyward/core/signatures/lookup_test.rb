# frozen_string_literal: true

require 'test_helper'
require 'tmpdir'

module LookupFixtures
  User = Data.define(:name)

  module Members
    def require_member = nil
  end

  class CurrentUser
    def call = nil
  end

  class Unsigned
    def call = nil
  end
end

describe Skyward::Core::Signatures::Lookup do
  let(:directory) { Dir.mktmpdir }
  let(:lookup) { Skyward::Core::Signatures::Lookup.new(directory) }

  after { FileUtils.rm_rf(directory) }

  def sign(rbs) = File.write(File.join(directory, 'lookup.rbs'), rbs)

  def written(function) = "(#{function.param_to_s}) -> #{function.return_to_s}"

  describe '#function' do
    it 'is nil for a method of a class with no name, without reading any signatures' do
      load = ->(_) { raise 'read' }

      assert_nil Skyward::Core::Signatures::Lookup.new(directory, load:).function(Class.new, :call)
    end

    it 'loads the signatures once' do
      loads = 0
      load = lambda do |path|
        loads += 1
        Skyward::Core::Signatures::LOADER.load(path)
      end
      lookup = Skyward::Core::Signatures::Lookup.new(directory, load:)
      2.times { lookup.function(LookupFixtures::CurrentUser, :call) }

      assert_equal 1, loads
    end

    it 'is nil for a class or a method with no signature' do
      sign("module LookupFixtures\n  class CurrentUser\n  end\nend\n")

      assert_equal(
        [nil, nil],
        [LookupFixtures::Unsigned, LookupFixtures::CurrentUser].map do |owner|
          lookup.function(owner, :call)
        end
      )
    end

    it "is nil for an alias of a method the class's own signature doesn't have" do
      sign("module LookupFixtures\n  class CurrentUser\n    alias call name\n  end\nend\n")

      assert_nil lookup.function(LookupFixtures::CurrentUser, :call)
    end

    it "is the method's type, with each class named from the root" do
      sign(<<~RBS)
        module LookupFixtures
          type id = Integer

          class CurrentUser
            def call: (id) -> (User | String | Undefined)
          end
        end
      RBS

      assert_equal '(::Integer) -> (::LookupFixtures::User | ::String | Undefined)',
                   written(lookup.function(LookupFixtures::CurrentUser, :call))
    end

    it 'names an alias it has no signature for from the root, through the class it belongs to' do
      sign("module LookupFixtures\n  class CurrentUser\n    def call: (User::role) -> Missing::role\n  end\nend\n")

      assert_equal '(::LookupFixtures::User::role) -> Missing::role',
                   written(lookup.function(LookupFixtures::CurrentUser, :call))
    end

    it "is an alias's type wherever a union or an optional names it" do
      sign(<<~RBS)
        module LookupFixtures
          type user = User | nil
          type found = user | String

          class CurrentUser
            def call: () -> found?
          end
        end
      RBS

      assert_equal '() -> (::LookupFixtures::User | nil | ::String)?',
                   written(lookup.function(LookupFixtures::CurrentUser, :call))
    end

    it 'keeps the name of an alias it has no signature for, or that names itself' do
      sign(<<~RBS)
        module LookupFixtures
          type looped = looped | String

          class CurrentUser
            def call: (undefined) -> looped
          end
        end
      RBS

      assert_equal '(undefined) -> (::LookupFixtures::looped | ::String)',
                   written(lookup.function(LookupFixtures::CurrentUser, :call))
    end

    it 'reads a method whose class has a parent with no signature' do
      sign("module LookupFixtures\n  class CurrentUser < Missing\n    def call: () -> String\n  end\nend\n")

      assert_equal '() -> ::String', written(lookup.function(LookupFixtures::CurrentUser, :call))
    end

    it 'reads an alias, a reader and an accessor as what they return' do
      members = ["alias call name\n    def name: () -> String", 'attr_reader call: String',
                 'attr_accessor call: String']
      read = members.map do |member|
        sign("module LookupFixtures\n  class CurrentUser\n    #{member}\n  end\nend\n")
        written(Skyward::Core::Signatures::Lookup.new(directory).function(LookupFixtures::CurrentUser, :call))
      end

      assert_equal ['() -> ::String'], read.uniq
    end

    it 'reads a method of a module' do
      sign("module LookupFixtures\n  module Members\n    def require_member: () -> nil\n  end\nend\n")

      assert_equal '() -> nil', written(lookup.function(LookupFixtures::Members, :require_member))
    end

    it "raises BootError for signatures a definition can't be built from" do
      sign("module LookupFixtures\n  class CurrentUser\n    def call: () -> nil\n    def call: () -> nil\n  end\nend\n")

      assert_raises_with_message(Skyward::Core::BootError, /\ACan't read the RBS signatures: .*call/) do
        lookup.function(LookupFixtures::CurrentUser, :call)
      end
    end
  end
end
