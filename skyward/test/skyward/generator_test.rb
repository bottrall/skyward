# frozen_string_literal: true

require 'skyward/generator'
require 'test_helper'

describe Skyward::Generator do
  it 'eager loads every file under its own part of the Skyward namespace, each named for its constant' do
    Zeitwerk::Loader.eager_load_all

    assert_includes Zeitwerk::Loader.all_dirs, File.expand_path('../../lib/skyward', __dir__)
  end
end
