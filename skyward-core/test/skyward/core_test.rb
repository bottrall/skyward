# frozen_string_literal: true

require 'test_helper'

describe Skyward::Core do
  it 'eager-loads every file, each named for its constant, under its own part of the Skyward namespace' do
    Zeitwerk::Loader.eager_load_all

    assert_includes Zeitwerk::Loader.all_dirs, File.expand_path('../../lib/skyward', __dir__)
  end

  it 'registers its own signatures' do
    builder = Skyward::Core::Signatures.load(File.expand_path('missing', __dir__))

    assert builder.env.class_decl?(RBS::TypeName.parse('::Skyward::Core::BootError'))
  end
end
