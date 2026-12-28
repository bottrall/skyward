# frozen_string_literal: true

require 'test_helper'

describe Skyward::API do
  it "loads every file under its own part of the Skyward namespace, each file's name matching its constant" do
    Zeitwerk::Loader.eager_load_all

    assert_includes Zeitwerk::Loader.all_dirs, File.expand_path('../../lib/skyward', __dir__)
  end

  it 'gives every API class the route declarations' do
    assert_kind_of Skyward::API::Endpoints::Declarations, Skyward::API
  end

  it 'gives Skyward the functions apps call on it' do
    assert_kind_of Skyward::API::Functions, Skyward
  end

  it 'declares the signatures of the APIs App mounts, and of none without an App' do
    without_app = Skyward::Core::Signatures::DECLARERS.declarations
    api = Class.new(Skyward::API) do
      get '/', returns: :string
      def index = 'Hello'
    end
    Object.const_set(:App, Skyward.app(logger: nil) { |app| app.mount api.new })
    declared = Skyward::Core::Signatures::DECLARERS.declarations

    assert_equal [[], [['def index: () -> ::String']]], [without_app, declared.map(&:body)]
  ensure
    Object.send(:remove_const, :App) if Object.const_defined?(:App)
  end
end
