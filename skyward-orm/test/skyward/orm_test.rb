# frozen_string_literal: true

require 'test_helper'
require_relative '../fixtures/tables/tables_fixtures'

describe Skyward::ORM do
  it 'loads every file under its own part of the Skyward namespace, each named for its constant' do
    Zeitwerk::Loader.eager_load_all

    assert_includes Zeitwerk::Loader.all_dirs, File.expand_path('../../lib/skyward', __dir__)
  end

  it "registers its signatures, which an app's table classes subclass" do
    builder = Skyward::Core::Signatures::LOADER.load(File.expand_path('missing', __dir__))

    assert builder.env.class_decl?(RBS::TypeName.parse('::Skyward::ORM::Record'))
  end

  it 'declares the types of each loaded table class' do
    declared = Skyward::Core::Signatures::DECLARERS.declarations.map(&:klass)

    assert_includes declared, TablesFixtures::Todo
  end

  it 'gives Skyward the functions apps call on it' do
    assert_kind_of Skyward::ORM::Functions, Skyward
  end
end
