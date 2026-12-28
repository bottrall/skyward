# frozen_string_literal: true

require 'test_helper'
require_relative '../../../../fixtures/boot/boot_fixtures'

describe Skyward::API::Assembly::Boot::Steps do
  steps = Skyward::API::Assembly::Boot::Steps
  let(:lookup) { Skyward::Core::Signatures::Lookup.new(BootFixtures::SIGNATURES) }

  define_method(:provided) { |callable| steps.providers({ current_user: callable }, lookup).fetch(:current_user) }

  def response(klass) = Skyward::API::Routing::Router::Response.new(klass:)

  def rbs(type) = RBS::Parser.parse_type(type)

  describe '.providers' do
    refused = "The :current_user provider's `call` is defined on a single object, such as a module or a class, and " \
              "Skyward API can't read the signature of those. Provide an instance of a class."

    it "refuses a provider that's a module" do
      assert_raises_with_message(Skyward::Core::BootError, refused) { provided(BootFixtures::ModuleProvider) }
    end

    it "refuses a provider that's a class with a class-level call" do
      assert_raises_with_message(Skyward::Core::BootError, refused) { provided(BootFixtures::ClassProvider) }
    end

    it 'reads nothing from a provider with no signature' do
      provider = provided(BootFixtures::UnsignedProvider.new)

      assert_equal [[], nil], [provider.responses, provider.value]
    end

    it 'reads nothing from a lambda, whose signature returns untyped' do
      provider = provided(->(_request) {})

      assert_equal [[], nil], [provider.responses, provider.value]
    end

    it 'compiles a serializer that answers any response value by its status for a provider with no signature' do
      assert_equal 403, provided(->(_request) {}).serializer.call(Skyward.forbidden('Admins only')).first
    end

    it "reads a provider's response values, and the rest of its return type as its value" do
      provider = provided(BootFixtures::CurrentUser.new)

      assert_equal [[response(Skyward::API::Responses::Unauthorized)], [rbs('::BootFixtures::User')]],
                   [provider.responses, provider.value]
    end

    it "reads the response values and the value out of a return type that's an alias" do
      provider = provided(BootFixtures::AliasedUser.new)

      assert_equal [[response(Skyward::API::Responses::Unauthorized)], [rbs('::BootFixtures::User')]],
                   [provider.responses, provider.value]
    end

    it 'reads no value from a provider that returns only responses' do
      assert_empty provided(BootFixtures::Guard.new).value
    end

    it "compiles a serializer for the provider's response values, whose errors name the provider" do
      assert_raises_with_message(
        Skyward::API::ReturnTypeError,
        "The :current_user provider returned Skyward::API::Responses::Forbidden, which isn't Skyward::API::Responses::Unauthorized"
      ) { provided(BootFixtures::CurrentUser.new).serializer.call(Skyward.forbidden('Admins only')) }
    end

    it 'reads the signature of a call inherited from a parent class' do
      assert_equal [rbs('::BootFixtures::User')], provided(Class.new(BootFixtures::CurrentUser).new).value
    end

    it "reads a Method's signature from the class that defines it, under its own name" do
      assert_equal [rbs('::BootFixtures::User')], provided(BootFixtures::Sessions.new.method(:user_for)).value
    end
  end

  describe '.hook' do
    let(:providers) { steps.providers({ current_user: BootFixtures::CurrentUser.new }, lookup) }

    define_method(:hook) { |klass| steps.hook(klass.new, klass.hooks.last, providers, lookup) }

    it "refuses a method the class doesn't have, with carets under its name" do
      assert_raises_with_message(Skyward::Core::BootError, <<~MESSAGE.chomp) { hook(BootFixtures::UndefinedHook) }
        BootFixtures::UndefinedHook before :audit
          BootFixtures::UndefinedHook has no method `audit`. Define it, or change the name.

            #{BootFixtures.at('UndefinedHook', 'before ')}
            before :audit
                   ^^^^^^
      MESSAGE
    end

    it 'suggests the closest method the class or a module it includes defines' do
      assert_raises_with_message(Skyward::Core::BootError, /\n  Did you mean before :require_member\?\z/) { hook(BootFixtures::MisspeltHook) }
    end

    it 'refuses an only: whose method has no route, with carets under it' do
      assert_raises_with_message(Skyward::Core::BootError, <<~MESSAGE.chomp) { hook(BootFixtures::UnroutedOnly) }
        BootFixtures::UnroutedOnly before :audit
          Its only: names `archive`, but no route of BootFixtures::UnroutedOnly is above that method, so the hook would never run. Name a method with a route, or leave out only:.

            #{BootFixtures.at('UnroutedOnly', 'before ')}
            before :audit, only: :archive
                                 ^^^^^^^^
      MESSAGE
    end

    it 'suggests the routed method closest to only:' do
      assert_raises_with_message(Skyward::Core::BootError, /\n  Did you mean only: :destroy\?\z/) { hook(BootFixtures::MisspeltOnly) }
    end

    it 'refuses a method that takes a positional argument' do
      assert_raises_with_message(Skyward::Core::BootError, /takes positional arguments or \*\*rest/) { hook(BootFixtures::PositionalHook) }
    end

    it "refuses a keyword that's neither provided nor request:, even one with a default, with carets under it" do
      assert_raises_with_message(Skyward::Core::BootError, <<~MESSAGE.chomp) { hook(BootFixtures::QueryHook) }
        BootFixtures::QueryHook before :require_page
          A hook runs before the inputs are read, so it takes only provided names and `request:`, but `page:` is neither. Provide it, or read it from `request:`.

            #{BootFixtures.at('QueryHook', 'def ')}
            def require_page(page: nil) = page
                             ^^^^^^^^^
      MESSAGE
    end

    it 'suggests the closest provided name' do
      assert_raises_with_message(Skyward::Core::BootError, /\n  Did you mean `current_user:`\?\z/) { hook(BootFixtures::MisspeltProvidedHook) }
    end

    it "refuses a keyword typed other than its provider's value, with carets under it" do
      assert_raises_with_message(Skyward::Core::BootError, <<~MESSAGE.chomp) { hook(BootFixtures::MistypedUserHook) }
        BootFixtures::MistypedUserHook before :require_member
          `current_user:` is typed as BootFixtures::Todo, but it's given BootFixtures::User. Give them the same type.

            #{BootFixtures.at('MistypedUserHook', 'def ')}
            def require_member(current_user:) = current_user
                               ^^^^^^^^^^^^^
      MESSAGE
    end

    it 'refuses a keyword whose provider returns only responses' do
      guarded = steps.providers({ current_user: BootFixtures::Guard.new }, lookup)

      assert_raises_with_message(
        Skyward::Core::BootError,
        /typed as BootFixtures::User, but it's given only responses\./
      ) { steps.hook(BootFixtures::Projects.new, BootFixtures::Projects.hooks.first, guarded, lookup) }
    end

    it 'refuses request: typed as anything but Skyward::API::Request' do
      assert_raises_with_message(
        Skyward::Core::BootError,
        /`request:` is typed as String, but it's given Skyward::API::Request\./
      ) { hook(BootFixtures::MistypedRequestHook) }
    end

    it "refuses a return type with anything but response values and nil, with carets under the method's name" do
      assert_raises_with_message(Skyward::Core::BootError, <<~MESSAGE.chomp) { hook(BootFixtures::BooleanHook) }
        BootFixtures::BooleanHook before :member?
          A hook returns nil to carry on, or a response value, such as Skyward::API::Responses::Forbidden, to stop the request, but its signature returns bool.

            #{BootFixtures.at('BooleanHook', 'def ')}
            def member? = false
                ^^^^^^^
      MESSAGE
    end

    it 'takes a typed keyword whose provider has no signature' do
      unsigned = steps.providers({ current_user: ->(_request) {} }, lookup)
      projects = BootFixtures::Projects

      assert_equal %i[current_user], steps.hook(projects.new, projects.hooks.first, unsigned, lookup).keywords
    end

    it 'takes a keyword its signature leaves untyped' do
      assert_equal [:current_user], hook(BootFixtures::UntypedUserHook).keywords
    end

    it 'reads the signature of a private method from the module that defines it' do
      found = hook(BootFixtures::Members)

      assert_equal [[:current_user], [:current_user], [response(Skyward::API::Responses::Forbidden)]],
                   [found.keywords, found.providers.map(&:name), found.responses]
    end

    it "takes request: without a provider, in the method's order" do
      found = hook(BootFixtures::Projects)

      assert_equal [%i[request current_user], [:current_user]], [found.keywords, found.providers.map(&:name)]
    end

    it "compiles a serializer for the hook's responses, whose errors name the hook" do
      assert_raises_with_message(
        Skyward::API::ReturnTypeError,
        "BootFixtures::Members#require_member returned false, which isn't Skyward::API::Responses::Forbidden | nil"
      ) { hook(BootFixtures::Members).serializer.call(false) }
    end

    describe 'with no signature' do
      let(:unsigned) { hook(BootFixtures::UnsignedHook) }

      it "raises for a value that's neither nil nor a response value" do
        assert_raises(Skyward::API::ReturnTypeError) { unsigned.serializer.call({ id: 1 }) }
      end

      it 'answers any response value by its status, and documents none' do
        assert_equal [[], 403], [unsigned.responses, unsigned.serializer.call(Skyward.forbidden('Admins only')).first]
      end
    end
  end
end
