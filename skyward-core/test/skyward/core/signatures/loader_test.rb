# frozen_string_literal: true

require 'test_helper'

describe Skyward::Core::Signatures::Loader do
  fixtures = File.expand_path('../../../fixtures/signatures', __dir__)
  app = File.join(fixtures, 'app')
  gem_sig = File.join(fixtures, 'gem')
  gem_id = RBS::TypeName.parse('::gem_id')
  relative = fixtures.delete_prefix("#{Dir.pwd}/")

  let(:loader) { Skyward::Core::Signatures::Loader.new }

  describe '#register' do
    it "adds a gem's signatures to every load" do
      loader.register(gem_sig)

      assert loader.load(app).env.type_alias_name?(gem_id)
    end

    it "ignores a path it already has, however it's spelled" do
      loader.register(gem_sig)
      loader.register(File.join(gem_sig, '..', 'gem'))

      assert loader.load(app).env.type_alias_name?(gem_id)
    end
  end

  describe '#load' do
    it 'returns the builder it last returned for signatures that are unchanged' do
      assert_same loader.load(app), loader.load(app)
    end

    it "returns it for the same directory, however it's spelled" do
      assert_same loader.load(app), loader.load(File.join(app, '..', 'app'))
    end

    it 'loads again for another directory' do
      refute_same loader.load(app), loader.load(gem_sig)
    end

    it 'loads again once a gem registers' do
      first = loader.load(app)
      loader.register(gem_sig)

      refute_same first, loader.load(app)
    end

    it "loads again when a file's contents change, though a rewrite within the same tick keeps its modification time" do
      Dir.mktmpdir do |directory|
        path = File.join(directory, 'todo.rbs')
        File.write(path, 'class Todo end')
        first = loader.load(directory)
        File.write(path, 'class Tod end')

        refute_same first, loader.load(directory)
      end
    end

    it 'loads again when a file moves' do
      Dir.mktmpdir do |directory|
        File.write(File.join(directory, 'todo.rbs'), 'class Todo end')
        first = loader.load(directory)
        File.rename(File.join(directory, 'todo.rbs'), File.join(directory, 'todos.rbs'))

        refute_same first, loader.load(directory)
      end
    end

    it "loads again when characters move from the end of a file's contents to the start of the next file's name" do
      Dir.mktmpdir do |directory|
        File.write(File.join(directory, 'a.rbs'), 'class A end # b')
        File.write(File.join(directory, 'c.rbs'), 'class C end')
        first = loader.load(directory)
        File.write(File.join(directory, 'a.rbs'), 'class A end # ')
        File.rename(File.join(directory, 'c.rbs'), File.join(directory, 'bc.rbs'))

        refute_same first, loader.load(directory)
      end
    end

    it 'allocates few objects to check unchanged signatures, because in a forked worker each copies memory it shares' do
      Dir.mktmpdir do |directory|
        files = 100
        files.times { |index| File.write(File.join(directory, "#{index}.rbs"), "class C#{index} end") }
        _held = loader.load(directory)
        before = GC.stat(:total_allocated_objects)
        loader.load(directory)
        allocated = GC.stat(:total_allocated_objects) - before

        assert_operator allocated, :<, files * 20
      end
    end

    it 'loads again once nothing holds the builder it returned' do
      id_from_an_ended_thread = Thread.new { loader.load(app).object_id }.value
      GC.start

      refute_equal id_from_an_ended_thread, loader.load(app).object_id
    end

    it 'loads every .rbs file under the directory, however deep' do
      env = loader.load(app).env

      assert(%w[::Todo ::NewTodo].all? { |name| env.class_decl?(RBS::TypeName.parse(name)) })
    end

    it "accepts a directory that doesn't exist" do
      assert_instance_of RBS::DefinitionBuilder, loader.load(File.join(fixtures, 'missing'))
    end

    it "leaves out a gem that hasn't registered" do
      refute loader.load(app).env.type_alias_name?(gem_id)
    end

    it 'includes the date library' do
      assert loader.load(app).env.class_decl?(RBS::TypeName.parse('::Date'))
    end

    it 'includes the time library' do
      assert_includes loader.load(app).build_singleton(RBS::TypeName.parse('::Time')).methods, :parse
    end

    it 'includes the bigdecimal library' do
      assert loader.load(app).env.class_decl?(RBS::TypeName.parse('::BigDecimal'))
    end

    it 'keeps only the builder it last returned' do
      first = loader.load(app)
      loader.load(gem_sig)

      refute_same first, loader.load(app)
    end

    it "raises BootError with an excerpt under the token that doesn't parse" do
      expected = <<~MESSAGE.chomp
        Can't load the RBS signatures: Syntax error: unexpected token for simple type.

            #{relative}/broken/broken.rbs:3
            end
            ^^^
      MESSAGE

      assert_raises_with_message(Skyward::Core::BootError, expected) { loader.load(File.join(fixtures, 'broken')) }
    end

    it 'raises again on the next load of signatures that failed' do
      broken = File.join(fixtures, 'broken')
      raised = 2.times.count do
        loader.load(broken)
        false
      rescue Skyward::Core::BootError
        true
      end

      assert_equal 2, raised
    end

    it 'raises BootError with an excerpt under each name of a duplicated declaration' do
      expected = <<~MESSAGE.chomp
        Can't load the RBS signatures: id is declared twice.

            #{relative}/duplicated/b.rbs:1
            type id = String
                 ^^

            #{relative}/duplicated/a.rbs:1
            type id = Integer
                 ^^
      MESSAGE

      assert_raises_with_message(Skyward::Core::BootError, expected) { loader.load(File.join(fixtures, 'duplicated')) }
    end

    it 'raises BootError with an excerpt under the new name of a duplicated class alias' do
      expected = <<~MESSAGE.chomp
        Can't load the RBS signatures: Foo is declared twice.

            #{relative}/duplicated_alias/foo.rbs:1
            class Foo = String
                  ^^^
            ...
            class Foo
                  ^^^
      MESSAGE

      assert_raises_with_message(Skyward::Core::BootError, expected) do
        loader.load(File.join(fixtures, 'duplicated_alias'))
      end
    end

    it 'raises BootError at load, before any definition is built, under the declaration whose generics mismatch' do
      expected = <<~MESSAGE.chomp
        Can't load the RBS signatures: Generic parameters mismatch: ::Box

            #{relative}/generic/b.rbs:1
            class Box[T, U]
                  ^^^
      MESSAGE

      assert_raises_with_message(Skyward::Core::BootError, expected) { loader.load(File.join(fixtures, 'generic')) }
    end
  end
end
