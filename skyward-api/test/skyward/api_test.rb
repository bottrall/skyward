# frozen_string_literal: true

require 'test_helper'
require_relative '../fixtures/boot/boot_fixtures'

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

  it 'declares the signatures of every API class, with the types of what App provides once there is one' do
    api = Class.new(Skyward::API) do
      get '/', returns: :string
      def index(user:) = user
    end
    declared = lambda do
      Skyward::Core::Signatures::DECLARERS.declarations.find { |declaration| declaration.klass == api }.body
    end
    without_app = declared.call
    app = Skyward.app(logger: nil, signatures: BootFixtures::SIGNATURES) do |builder|
      builder.provide :user, BootFixtures::CurrentUser.new
    end
    Object.const_set(:App, app)

    assert_equal(
      [['def index: (user: untyped) -> ::String'], ['def index: (user: ::BootFixtures::User) -> ::String']],
      [without_app, declared.call]
    )
  ensure
    Object.send(:remove_const, :App) if Object.const_defined?(:App)
  end
end
