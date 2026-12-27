# frozen_string_literal: true

require 'stringio'
require 'tmpdir'
require 'test_helper'
require_relative '../../../fixtures/boot/boot_fixtures'

describe Skyward::API::Assembly::Boot do
  types = Skyward::Core::Types
  fixtures = File.expand_path('../../../fixtures/boot', __dir__)
  reader = types::Reader.new(Skyward::Core::Signatures.load(File.join(fixtures, 'sig')))
  relative = fixtures.delete_prefix("#{Dir.pwd}/")
  excerpt_header = lambda do |file, owner, snippet|
    lines = File.readlines(File.join(fixtures, file))
    start = lines.index { |line| line.include?(owner) }.to_i
    "#{relative}/#{file}:#{start + lines.drop(start).index { |line| line.include?(snippet) }.to_i + 1}"
  end
  at = ->(owner, snippet) { excerpt_header.call('boot_fixtures.rb', "  #{owner} = ", snippet) }

  integer = types::Scalar.new(name: :integer)
  untyped = types::Scalar.new(name: :untyped)
  todo = types::Named.new(
    name: 'BootFixtures::Todo',
    klass: BootFixtures::Todo,
    fields: [
      types::Field.new(name: :id, type: integer, required: true),
      types::Field.new(name: :title, type: types::Scalar.new(name: :string), required: true)
    ]
  )

  define_method(:boot) do |*mounts, providers: {}, strict: false, env: {}|
    Skyward::API::Assembly::Boot.endpoints(
      mounts.map { |api, at| Skyward::API::Assembly::Builder::Mount.new(api:, at:) },
      providers:,
      reader:,
      max_body_size: 10,
      strict:,
      env:
    )
  end

  define_method(:refusal) do |*mounts, providers: {}, strict: false, env: {}|
    assert_raises(Skyward::Core::BootError) { boot(*mounts, providers:, strict:, env:) }.message
  end

  def keyword(name, source, required, type)
    Skyward::API::Routing::Router::Keyword.new(name:, source:, required:, type:)
  end

  let(:todos) { BootFixtures::Todos.new }

  let(:authenticated) { BootFixtures::Authenticated.new }
  let(:current_user) { BootFixtures::CurrentUser.new }
  let(:tenant) { ->(request) { request.headers['x-tenant'] } }

  def provided(api, to, **providers) = endpoint(boot([api, '/'], providers:), to).providers

  def response(klass) = Skyward::API::Routing::Router::Response.new(klass:)

  def hooked(endpoints) = endpoints.to_h { |found| [found.to, found.hooks.map { |hook| hook.callable.name }] }

  def rbs(type) = RBS::Parser.parse_type(type)

  def endpoint(endpoints, to, verb = 'GET') = endpoints.find { |found| found.to == to && found.verb == verb }

  def load_api(path, source)
    File.write(path, source)
    namespace = Module.new
    load(path, namespace)
    namespace::API
  end

  describe '.endpoints' do
    it 'refuses a summary with a line break, with carets under the summary' do
      assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::Summarised.new, '/'])
        BootFixtures::Summarised#index (GET /)
          Its summary: has a line break, but a summary is one line. Put the rest in description:.

            #{at.call('Summarised', 'get ')}
            get '/', to: :index, summary: "List todos.\\nNewest first."
                                          ^^^^^^^^^^^^^^^^^^^^^^^^^^^^
      MESSAGE
    end

    it 'builds an endpoint for each route, in mount order and then declaration order' do
      endpoints = boot([todos, '/todos'], [BootFixtures::NewForm.new, '/forms'])

      assert_equal %i[index index show create destroy new_form], endpoints.map(&:to)
    end

    it 'builds an endpoint for each prefix an object is mounted at' do
      form = BootFixtures::NewForm.new

      assert_equal [['', 'todos', 'new'], ['', 'tasks', 'new']], boot([form, '/todos'], [form, '/tasks']).map(&:pattern)
    end

    it "records the route's verb, the object and the method" do
      show = endpoint(boot([todos, '/todos']), :show)

      assert_equal ['GET', todos, :show], [show.verb, show.api, show.to]
    end

    it "keeps the route's label, summary and description" do
      show = endpoint(boot([BootFixtures::Documented.new, '/todos']), :show)

      assert_equal ['BootFixtures::Documented#show (GET /todos/:id)', 'Fetch a todo.', "It's *Markdown*."],
                   [show.label, show.summary, show.description]
    end

    it "keeps the method's signature as its signature file writes it" do
      assert_equal '(?done: bool?, ?tags: Array[:low | :high]) -> Array[Todo]',
                   endpoint(boot([todos, '/todos']), :index).signature
    end

    it "keeps a signature wrapped over several lines as it's wrapped" do
      assert_equal "(id: Integer)\n               -> (Todo | :gone)?",
                   endpoint(boot([todos, '/todos']), :destroy, 'DELETE').signature
    end

    it "writes an untyped endpoint's signature as rbs-inline would, with each keyword and the return untyped" do
      assert_equal '(name: untyped, ?shout: untyped, ?request: untyped) -> untyped',
                   endpoint(boot([BootFixtures::Unsigned.new, '/']), :greet).signature
    end

    it 'writes an untyped endpoint with no keywords as taking none' do
      assert_equal '() -> untyped', endpoint(boot([BootFixtures::UnsignedMethod.new, '/']), :index).signature
    end

    it "joins the prefix to a route's path with one slash, as a pattern of segments and parameters" do
      assert_equal ['', 'todos', :id], endpoint(boot([todos, '/todos']), :show).pattern
    end

    it 'joins the prefix to a root route without a trailing slash' do
      assert_equal ['', 'todos'], endpoint(boot([todos, '/todos']), :index).pattern
    end

    it "drops a trailing slash from the prefix and the route's path" do
      assert_equal ['', 'todos', 'done'], boot([todos, '/todos/']).fetch(1).pattern
    end

    it 'puts a route mounted at / at its own path' do
      assert_equal ['', :id], endpoint(boot([todos, '/']), :show).pattern
    end

    describe 'providers' do
      it "refuses a provider that's a module" do
        expected = "The :current_user provider's `call` is defined on a single object, such as a module or a " \
                   "class, and Skyward API can't read the signature of those. Provide an instance of a class."

        assert_raises_with_message(Skyward::Core::BootError, expected) do
          provided(authenticated, :me, current_user: BootFixtures::ModuleProvider)
        end
      end

      it "refuses a provider that's a class with a class-level call" do
        expected = "The :current_user provider's `call` is defined on a single object, such as a module or a " \
                   "class, and Skyward API can't read the signature of those. Provide an instance of a class."

        assert_raises_with_message(Skyward::Core::BootError, expected) do
          provided(authenticated, :me, current_user: BootFixtures::ClassProvider)
        end
      end

      it 'reads nothing from a provider with no signature' do
        provider = provided(authenticated, :me, current_user: BootFixtures::UnsignedProvider.new).first

        assert_equal [[], nil], [provider.responses, provider.value]
      end

      it 'reads nothing from a lambda, whose signature returns untyped' do
        provider = provided(authenticated, :me, current_user: ->(_request) {}).first

        assert_equal [[], nil], [provider.responses, provider.value]
      end

      it 'compiles a serializer that answers any response value by its status for a provider with no signature' do
        serializer = provided(authenticated, :me, current_user: tenant).first.serializer

        assert_equal 403, serializer.call(Skyward.forbidden('Admins only')).first
      end

      it "reads a provider's response values, and the rest of its return type as its value" do
        provider = provided(authenticated, :me, current_user:).first

        assert_equal [[response(Skyward::API::Responses::Unauthorized)], [rbs('::BootFixtures::User')]],
                     [provider.responses, provider.value]
      end

      it "compiles a serializer for the provider's response values, whose errors name the provider" do
        serializer = provided(authenticated, :me, current_user:).first.serializer

        assert_raises_with_message(
          Skyward::API::ReturnTypeError,
          "The :current_user provider returned Skyward::API::Responses::Forbidden, which isn't Skyward::API::Responses::Unauthorized"
        ) do
          serializer.call(Skyward.forbidden('Admins only'))
        end
      end

      it 'reads the signature of a call inherited from a parent class' do
        provider = provided(authenticated, :me, current_user: Class.new(BootFixtures::CurrentUser).new).first

        assert_equal [[response(Skyward::API::Responses::Unauthorized)], [rbs('::BootFixtures::User')]],
                     [provider.responses, provider.value]
      end

      it "reads a Method's signature from the module that defines it, under its own name" do
        provider = provided(authenticated, :me, current_user: BootFixtures::Sessions.new.method(:user_for)).first

        assert_equal [[response(Skyward::API::Responses::Unauthorized)], [rbs('::BootFixtures::User')]],
                     [provider.responses, provider.value]
      end
    end

    describe 'hooks' do
      let(:projects) { boot([BootFixtures::Projects.new, '/'], providers: { current_user: }) }

      it "refuses a method the class doesn't have, with carets under its name" do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::UndefinedHook.new, '/'])
          BootFixtures::UndefinedHook before :audit
            BootFixtures::UndefinedHook has no method `audit`. Define it, or change the name.

              #{at.call('UndefinedHook', 'before ')}
              before :audit
                     ^^^^^^
        MESSAGE
      end

      it 'suggests the closest method the class or a module it includes defines' do
        assert_match(/\n  Did you mean before :require_member\?\z/, refusal([BootFixtures::MisspeltHook.new, '/']))
      end

      it "refuses an only: that no route names, with carets under it, even when it's a method" do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::UnroutedOnly.new, '/'])
          BootFixtures::UnroutedOnly before :audit
            Its only: names `archive`, but no route of BootFixtures::UnroutedOnly does, so the hook would never run. Name a method that a route names, or leave out only:.

              #{at.call('UnroutedOnly', 'before ')}
              before :audit, only: :archive
                                   ^^^^^^^^
        MESSAGE
      end

      it 'suggests the routed method closest to only:' do
        assert_match(/\n  Did you mean only: :destroy\?\z/, refusal([BootFixtures::MisspeltOnly.new, '/']))
      end

      it 'labels an RBS error from reading the signature' do
        assert_match(
          /\ABootFixtures::MisspeltSignatureHook before :require_member\n  Can't read the RBS signatures: /,
          refusal([BootFixtures::MisspeltSignatureHook.new, '/'])
        )
      end

      it 'refuses a method that takes a positional argument' do
        assert_match(/takes positional arguments or \*\*rest/, refusal([BootFixtures::PositionalHook.new, '/']))
      end

      it 'refuses request: typed as anything but Skyward::API::Request' do
        assert_match(
          /`request:` is always the Skyward::API::Request, but its signature types it as String\./,
          refusal([BootFixtures::MistypedRequestHook.new, '/'])
        )
      end

      it "refuses a keyword typed other than its provider's value" do
        assert_match(
          /`current_user:` is typed as BootFixtures::Todo, but the :current_user provider returns BootFixtures::User/,
          refusal([BootFixtures::MistypedUserHook.new, '/'], providers: { current_user: })
        )
      end

      it "refuses a keyword that's neither provided nor request:, even one with a default, with carets under it" do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::QueryHook.new, '/'], providers: { current_user: })
          BootFixtures::QueryHook before :require_page
            A hook runs before the inputs are read, so it takes only provided names and `request:`, but `page:` is neither. Provide it, or read it from `request:`.

              #{at.call('QueryHook', 'def ')}
              def require_page(page: nil) = page
                               ^^^^^^^^^
        MESSAGE
      end

      it 'suggests the closest provided name' do
        assert_match(
          /\n  Did you mean `current_user:`\?\z/,
          refusal([BootFixtures::MisspeltProvidedHook.new, '/'], providers: { current_user: })
        )
      end

      it "refuses a return type with anything but response values and nil, with carets under the method's name" do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::BooleanHook.new, '/'])
          BootFixtures::BooleanHook before :member?
            A hook returns nil to carry on, or a response value, such as Skyward::API::Responses::Forbidden, to stop the request, but its signature returns bool.

              #{at.call('BooleanHook', 'def ')}
              def member? = false
                  ^^^^^^^
        MESSAGE
      end

      it 'puts a hook before every endpoint, and one with only: before the endpoint it names, in order' do
        assert_equal({ index: [:require_member], destroy: %i[require_member require_owner] }, hooked(projects))
      end

      it "puts a parent's hooks before a subclass's own endpoints" do
        endpoints = boot([BootFixtures::ArchivedProjects.new, '/'], providers: { current_user: })

        assert_equal [:require_member], hooked(endpoints).fetch(:archived)
      end

      it "leaves another mount's endpoints alone" do
        endpoints = boot(
          [BootFixtures::Projects.new, '/'],
          [BootFixtures::Hello.new, '/hello'],
          providers: { current_user: }
        )

        assert_empty hooked(endpoints).fetch(:greet)
      end

      it 'reads the signature of a private method from the module that defines it' do
        hook = boot([BootFixtures::Members.new, '/'], providers: { current_user: }).first.hooks.first

        assert_equal [[:current_user], [:current_user], [response(Skyward::API::Responses::Forbidden)]],
                     [hook.keywords, hook.providers.map(&:name), hook.responses]
      end

      it "takes request: without a provider, in the method's order" do
        hook = endpoint(projects, :destroy, 'DELETE').hooks.last

        assert_equal [%i[request current_user], [:current_user]], [hook.keywords, hook.providers.map(&:name)]
      end

      it "compiles a serializer for the hook's responses, whose errors name the hook" do
        hook = projects.first.hooks.first

        assert_raises_with_message(
          Skyward::API::ReturnTypeError,
          "BootFixtures::Projects#require_member returned false, which isn't Skyward::API::Responses::Forbidden | nil"
        ) do
          hook.serializer.call(false)
        end
      end

      describe 'with no signature' do
        let(:unsigned) { boot([BootFixtures::UnsignedHook.new, '/'], providers: { current_user: }).first.hooks.first }

        it "raises for a value that's neither nil nor a response value" do
          assert_raises(Skyward::API::ReturnTypeError) { unsigned.serializer.call({ id: 1 }) }
        end

        it 'answers any response value by its status, and documents none' do
          assert_equal [[], 403], [unsigned.responses, unsigned.serializer.call(Skyward.forbidden('Admins only')).first]
        end
      end

      it "compiles the hooks into the endpoint's inputs" do
        inputs = projects.first.inputs

        assert_equal 401, inputs.call({ 'skyward.request_id' => 'abc-123' }, {}).first
      end
    end

    it 'puts a root route mounted at / at /' do
      assert_equal ['', ''], endpoint(boot([todos, '/']), :index).pattern
    end

    describe 'shadowing' do
      it 'refuses a route that a route before it in the same class matches every path of, under both paths' do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::StaticLast.new, '/'])
          BootFixtures::StaticLast#new_form (GET /new)
            BootFixtures::StaticLast#show (GET /:id) is tried first and matches every path this route does, so this route is never reached. Declare the static route first.

              #{at.call('StaticLast', 'get ')}
              get '/:id', to: :show
                   ^^^^
              get '/new', to: :new_form
                   ^^^^
        MESSAGE
      end

      it 'refuses a route that a route in an earlier mount matches every path of' do
        assert_equal <<~MESSAGE.chomp, refusal([todos, '/todos'], [BootFixtures::NewForm.new, '/todos'])
          BootFixtures::NewForm#new_form (GET /todos/new)
            BootFixtures::Todos#show (GET /todos/:id) is tried first and matches every path this route does, so this route is never reached. Declare the static route first.

              #{at.call('Todos', "get '/:id'")}
              get '/:id', to: :show
                   ^^^^
              ...
              get '/new', to: :new_form
                   ^^^^
        MESSAGE
      end

      it 'refuses a route with the same shape as one before it' do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::SameShape.new, '/'])
          BootFixtures::SameShape#find (GET /:todo_id)
            BootFixtures::SameShape#show (GET /:id) is tried first and matches exactly the same paths, so this route is never reached. Remove one of them, or change a path.

              #{at.call('SameShape', 'get ')}
              get '/:id', to: :show
                   ^^^^
              get '/:todo_id', to: :find
                   ^^^^^^^^^
        MESSAGE
      end

      it 'allows a static route declared before a parameter in its place' do
        assert_equal 2, boot([BootFixtures::StaticFirst.new, '/']).size
      end

      it 'allows the root path after a parameter, which never matches an empty segment' do
        assert_equal 2, boot([BootFixtures::RootLast.new, '/']).size
      end
    end

    describe 'the method' do
      it "refuses a method the class doesn't have, with carets under to:, and no hint when it has no method close" do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::Unrouted.new, '/'])
          BootFixtures::Unrouted#index (GET /)
            BootFixtures::Unrouted has no public method `index`. Define it as a public method, or change to:.

              #{at.call('Unrouted', 'get ')}
              get '/', to: :index
                           ^^^^^^
        MESSAGE
      end

      it 'refuses a private method, saying to move it above private' do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::Private.new, '/'])
          BootFixtures::Private#index (GET /)
            BootFixtures::Private has no public method `index`. Define it as a public method, or change to:.

              #{at.call('Private', 'get ')}
              get '/', to: :index
                           ^^^^^^
            index is private. Move it above `private`.
        MESSAGE
      end

      it 'refuses a protected method, saying to move it above protected' do
        assert_match(
          /\n  index is protected\. Move it above `protected`\.\z/,
          refusal([BootFixtures::Protected.new, '/'])
        )
      end

      it "suggests the class's own public method closest to to:" do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::Misrouted.new, '/'])
          BootFixtures::Misrouted#indx (GET /)
            BootFixtures::Misrouted has no public method `indx`. Define it as a public method, or change to:.

              #{at.call('Misrouted', 'get ')}
              get '/', to: :indx
                           ^^^^^
            Did you mean to: :index?
        MESSAGE
      end

      it 'refuses a method that takes a positional argument, with carets under its parameters' do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::Positional.new, '/'])
          BootFixtures::Positional#show (GET /:id)
            The method takes positional arguments or **rest, but Skyward API passes only named keywords. Take each input as a keyword, such as `id:`.

              #{at.call('Positional', 'def ')}
              def show(id) = { id: }
                       ^^
        MESSAGE
      end

      it 'refuses a method that takes **rest' do
        assert_match(/takes positional arguments or \*\*rest/, refusal([BootFixtures::KeywordRest.new, '/']))
      end

      it 'refuses a method with no signature that takes a positional argument' do
        assert_match(/takes positional arguments or \*\*rest/, refusal([BootFixtures::UnsignedPositional.new, '/']))
      end

      it "takes a class with no signature as untyped, with the method's own keywords" do
        greet = endpoint(boot([BootFixtures::Unsigned.new, '/']), :greet)
        expected = [
          [keyword(:name, :path, true, untyped), keyword(:shout, :query, false, untyped),
           keyword(:request, :request, false, Skyward::API::Assembly::Boot::REQUEST_TYPE)],
          [untyped]
        ]

        assert_equal expected, [greet.keywords, greet.returns]
      end

      it 'takes a method with no signature as untyped' do
        index = endpoint(boot([BootFixtures::UnsignedMethod.new, '/']), :index)

        assert_equal [[], [untyped]], [index.keywords, index.returns]
      end
    end

    describe 'a stale signature' do
      it 'refuses a signature whose keywords have other names' do
        assert_equal "BootFixtures::Renamed#index (GET /)\n  " \
                     'The method takes (limit:), but its signature takes (count: Integer), ' \
                     'so the signature is stale. Run rbs-inline, or update the signature.',
                     refusal([BootFixtures::Renamed.new, '/'])
      end

      it 'refuses a signature that requires a keyword the method makes optional' do
        assert_match(
          /The method takes \(\?limit:\), but its signature takes \(limit: Integer\)/,
          refusal([BootFixtures::MadeOptional.new, '/'])
        )
      end

      it 'refuses a signature with positional parameters' do
        assert_match(
          /The method takes \(id:\), but its signature takes \(Integer id\)/,
          refusal([BootFixtures::SignedPositionally.new, '/'])
        )
      end

      it 'refuses a signature with untyped parameters' do
        assert_match(
          /The method takes \(id:\), but its signature takes \(\?\)/,
          refusal([BootFixtures::SignedUntyped.new, '/'])
        )
      end
    end

    describe 'a path parameter the method has no keyword for' do
      it 'refuses it, suggesting the keyword that ends in _<parameter>' do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::Unnamed.new, '/'])
          BootFixtures::Unnamed#show (GET /:id)
            The route has a path parameter :id, but the method has no `id:` keyword. Add `id:` to the method, or rename the path parameter.

              #{at.call('Unnamed', 'def ')}
              get '/:id', to: :show
              ...
              def show(todo_id:) = { todo_id: }
                       ^^^^^^^^
            Did you mean `def show(id:)`?
        MESSAGE
      end

      it 'suggests a misspelt keyword' do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::Misspelt.new, '/'])
          BootFixtures::Misspelt#show (GET /:todo_id)
            The route has a path parameter :todo_id, but the method has no `todo_id:` keyword. Add `todo_id:` to the method, or rename the path parameter.

              #{at.call('Misspelt', 'def ')}
              get '/:todo_id', to: :show
              ...
              def show(todo_idd:) = { todo_idd: }
                       ^^^^^^^^^
            Did you mean `def show(todo_id:)`?
        MESSAGE
      end

      it 'suggests the keyword the parameter ends in _<keyword> of' do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::Renested.new, '/'])
          BootFixtures::Renested#show (GET /:todo_id)
            The route has a path parameter :todo_id, but the method has no `todo_id:` keyword. Add `todo_id:` to the method, or rename the path parameter.

              #{at.call('Renested', 'def ')}
              get '/:todo_id', to: :show
              ...
              def show(id:) = { id: }
                       ^^^
            Did you mean `def show(todo_id:)`?
        MESSAGE
      end

      it 'suggests only a keyword that would come from the query string, renamed among the others' do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::Nested.new, '/'], providers: { user_id: tenant })
          BootFixtures::Nested#show (GET /:list_id/:id)
            The route has a path parameter :id, but the method has no `id:` keyword. Add `id:` to the method, or rename the path parameter.

              #{at.call('Nested', 'def ')}
              get '/:list_id/:id', to: :show
              ...
              def show(list_id:, user_id:, todo_id:) = { list_id:, user_id:, todo_id: }
                                           ^^^^^^^^
            Did you mean `def show(list_id:, user_id:, id:)`?
        MESSAGE
      end

      it 'suggests nothing when several keywords match, with carets under the parameters' do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::Ambiguous.new, '/'])
          BootFixtures::Ambiguous#show (GET /:id)
            The route has a path parameter :id, but the method has no `id:` keyword. Add `id:` to the method, or rename the path parameter.

              #{at.call('Ambiguous', 'def ')}
              get '/:id', to: :show
              ...
              def show(todo_id:, list_id:) = { todo_id:, list_id: }
                       ^^^^^^^^^^^^^^^^^^
        MESSAGE
      end

      it 'suggests nothing when no keyword matches' do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::Unmatched.new, '/'])
          BootFixtures::Unmatched#show (GET /:id)
            The route has a path parameter :id, but the method has no `id:` keyword. Add `id:` to the method, or rename the path parameter.

              #{at.call('Unmatched', 'def ')}
              get '/:id', to: :show
              ...
              def show(limit: 10) = { limit: }
                       ^^^^^^^^^
        MESSAGE
      end

      it 'suggests nothing for a keyword on a later line than the parameter list starts on' do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::Wrapped.new, '/'])
          BootFixtures::Wrapped#show (GET /:id)
            The route has a path parameter :id, but the method has no `id:` keyword. Add `id:` to the method, or rename the path parameter.

              #{at.call('Wrapped', 'todo_id: nil')}
              get '/:id', to: :show
              ...
                todo_id: nil
                ^^^^^^^^^^^^
        MESSAGE
      end

      it 'suggests nothing for a parameter list that starts on a line after `def`, with carets under the keyword' do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::Opened.new, '/'])
          BootFixtures::Opened#show (GET /:id)
            The route has a path parameter :id, but the method has no `id:` keyword. Add `id:` to the method, or rename the path parameter.

              #{at.call('Opened', 'todo_id: nil')}
              get '/:id', to: :show
              ...
                todo_id: nil,
                ^^^^^^^^^^^^
        MESSAGE
      end

      it 'suggests nothing for a parameter list that runs on from the `def` line, with carets under the keyword' do
        Dir.mktmpdir do |directory|
          path = File.join(directory, 'continued.rb')
          api = load_api(path, <<~RUBY)
            API = Class.new(Skyward::API) do
              get '/:id', to: :show

              def show(todo_id: nil,
                       limit: 10)
                { todo_id:, limit: }
              end
            end
          RUBY

          assert_equal <<~MESSAGE.chomp, refusal([api.new, '/'])
            #{api}#show (GET /:id)
              The route has a path parameter :id, but the method has no `id:` keyword. Add `id:` to the method, or rename the path parameter.

                #{path}:4
                get '/:id', to: :show
                ...
                def show(todo_id: nil,
                         ^^^^^^^^^^^^
          MESSAGE
        end
      end

      it 'suggests the name written on the `def` for a routed alias' do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::Aliased.new, '/'])
          BootFixtures::Aliased#find (GET /:id)
            The route has a path parameter :id, but the method has no `id:` keyword. Add `id:` to the method, or rename the path parameter.

              #{at.call('Aliased', 'def ')}
              get '/:id', to: :find
              ...
              def show(todo_id:) = { todo_id: }
                       ^^^^^^^^
            Did you mean `def show(id:)`?
        MESSAGE
      end

      it "gives no excerpt or hint for a route and method in a file that isn't on disk" do
        api = Dir.mktmpdir do |directory|
          load_api(File.join(directory, 'gone.rb'), <<~RUBY)
            API = Class.new(Skyward::API) do
              get '/:id', to: :show

              def show(todo_id:) = { todo_id: }
            end
          RUBY
        end

        assert_equal "#{api}#show (GET /:id)\n  " \
                     'The route has a path parameter :id, but the method has no `id:` keyword. ' \
                     'Add `id:` to the method, or rename the path parameter.',
                     refusal([api.new, '/'])
      end
    end

    describe 'provided keywords' do
      it "refuses a path parameter that's provided, with carets under the parameter and the keyword" do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::ProvidedPath.new, '/'], providers: { current_user: })
          BootFixtures::ProvidedPath#show (GET /:current_user)
            The route has a path parameter :current_user, but :current_user is provided too, so `current_user:` can't be both. Rename the path parameter, or provide another name.

              #{at.call('ProvidedPath', 'get ')}
              get '/:current_user', to: :show
                    ^^^^^^^^^^^^^
              ...
              def show(current_user:) = Todo.new(id: 1, title: current_user)
                       ^^^^^^^^^^^^^
        MESSAGE
      end

      it "refuses a keyword typed other than its provider's value, with carets under the keyword" do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::MistypedUser.new, '/'], providers: { current_user: })
          BootFixtures::MistypedUser#index (GET /)
            `current_user:` is typed as BootFixtures::Todo, but the :current_user provider returns BootFixtures::User, besides any responses. Give them the same type.

              #{at.call('MistypedUser', 'def ')}
              def index(current_user:) = [current_user]
                        ^^^^^^^^^^^^^
        MESSAGE
      end

      it 'refuses a keyword whose provider returns only responses' do
        assert_match(
          /`admin:` is typed as BootFixtures::User, but the :admin provider returns only responses\./,
          refusal([BootFixtures::Guarded.new, '/'], providers: { admin: BootFixtures::Guard.new })
        )
      end

      it 'takes a provided keyword from its provider, never the query string' do
        me = endpoint(boot([authenticated, '/'], providers: { current_user: }), :me)

        providers = me.providers.map { |provider| [provider.name, provider.callable] }

        assert_equal [[], [[:current_user, current_user]]], [me.keywords, providers]
      end

      it "takes any provider's value for an untyped endpoint's keyword, with its responses, never the query string" do
        index = endpoint(boot([BootFixtures::UnsignedProvided.new, '/'], providers: { current_user: }), :index)

        providers = index.providers.map { |provider| [provider.name, provider.responses] }

        assert_equal [[keyword(:limit, :query, false, untyped)], [[:current_user, [response(Skyward::API::Responses::Unauthorized)]]]],
                     [index.keywords, providers]
      end

      it "takes any provider's value for a keyword its signature types untyped, nullable or not" do
        providers = { current_user:, visitor: BootFixtures::Visitor.new }
        index = endpoint(boot([BootFixtures::UntypedProvided.new, '/'], providers:), :index)

        assert_equal %i[current_user visitor], index.providers.map(&:name)
      end

      it "compares a nullable union with its provider's value in any order" do
        provider = provided(BootFixtures::Visiting.new, :index, visitor: BootFixtures::Visitor.new).first

        assert_equal [response(Skyward::API::Responses::Unauthorized)], provider.responses
      end

      it "keeps an endpoint's providers in its keywords' order, apart from its other keywords" do
        index = endpoint(boot([authenticated, '/'], providers: { current_user:, tenant: }), :index)

        assert_equal [%i[tenant current_user], [:limit]], [index.providers.map(&:name), index.keywords.map(&:name)]
      end

      it "compiles the providers into the endpoint's inputs" do
        inputs = endpoint(boot([authenticated, '/'], providers: { current_user: }), :me).inputs

        assert_equal 401, inputs.call({ 'skyward.request_id' => 'abc-123' }, {}).first
      end
    end

    describe 'keywords and the return type' do
      it "refuses a keyword whose type can't be read, with carets under the keyword" do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::TupleQuery.new, '/'])
          BootFixtures::TupleQuery#index (GET /)
            The type of `range:` can't be read: Skyward API doesn't read [ Integer, Integer ]. Use Array[T], or a record instead.

              #{at.call('TupleQuery', 'def ')}
              def index(range:) = { range: }
                        ^^^^^^
        MESSAGE
      end

      it "refuses a keyword whose type can't be read with no excerpt, for a method with no def to point at" do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::DefinedTupleQuery.new, '/'])
          BootFixtures::DefinedTupleQuery#index (GET /)
            The type of `range:` can't be read: Skyward API doesn't read [ Integer, Integer ]. Use Array[T], or a record instead.
        MESSAGE
      end

      describe 'request:' do
        let(:requesting) { boot([BootFixtures::Requesting.new, '/']) }

        it 'refuses request: typed as anything but Skyward::API::Request, with carets under the keyword' do
          assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::MistypedRequest.new, '/'])
            BootFixtures::MistypedRequest#index (GET /)
              `request:` is always the Skyward::API::Request, but its signature types it as String. Type it as Skyward::API::Request, or rename the keyword.

                #{at.call('MistypedRequest', 'def ')}
                def index(request:) = { request: }
                          ^^^^^^^^
          MESSAGE
        end

        it 'takes request: from the request, never the query string' do
          expected = [keyword(:request, :request, true, Skyward::API::Assembly::Boot::REQUEST_TYPE)]

          assert_equal expected, endpoint(requesting, :index).keywords
        end

        it 'takes request: with a default' do
          assert_equal keyword(:request, :request, false, Skyward::API::Assembly::Boot::REQUEST_TYPE),
                       endpoint(requesting, :show).keywords.last
        end

        it 'takes request: typed untyped, as rbs-inline writes it, as the request' do
          assert_equal keyword(:request, :request, false, Skyward::API::Assembly::Boot::REQUEST_TYPE),
                       endpoint(boot([BootFixtures::Inlined.new, '/']), :greet).keywords.last
        end
      end

      it 'names the class and reader where an unreadable type was found' do
        assert_match(
          /doesn't read Hash\[Symbol, untyped\], at BootFixtures::Holder#tags\./,
          refusal([BootFixtures::HashBody.new, '/'])
        )
      end

      it "suggests the class name closest to an unreadable type's" do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::MisspeltBody.new, '/'])
          BootFixtures::MisspeltBody#create (POST /)
            The type of `body:` can't be read: Skyward API doesn't read Strng, at BootFixtures::Listing#title. Use a record, or a class with public typed attr_readers instead.

              #{at.call('MisspeltBody', 'def ')}
              def create(body:) = body
                         ^^^^^
            Did you mean String?
        MESSAGE
      end

      it 'refuses an array in the path, with carets under the keyword' do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::ArrayPath.new, '/'])
          BootFixtures::ArrayPath#show (GET /:ids)
            `ids:` comes from the path, which can't carry an array. Give it a type such as String, Integer or an enum.

              #{at.call('ArrayPath', 'def ')}
              def show(ids:) = { ids: }
                       ^^^^
        MESSAGE
      end

      it 'refuses a hash in the path' do
        assert_match(
          /`scores:` comes from the path, which can't carry a hash\./,
          refusal([BootFixtures::HashPath.new, '/'])
        )
      end

      it 'refuses a class in the path' do
        assert_match(
          /`todo:` comes from the path, which can't carry BootFixtures::Todo, a class\./,
          refusal([BootFixtures::ClassPath.new, '/'])
        )
      end

      it 'refuses a record in the query string' do
        assert_match(
          /`filter:` comes from the query string, which can't carry a record\./,
          refusal([BootFixtures::RecordQuery.new, '/'])
        )
      end

      it 'refuses a nullable hash in the query string' do
        assert_match(
          /`scores:` comes from the query string, which can't carry a hash\./,
          refusal([BootFixtures::HashQuery.new, '/'])
        )
      end

      it 'refuses a nullable class in the query string' do
        assert_match(
          /`like:` comes from the query string, which can't carry BootFixtures::Todo, a class\./,
          refusal([BootFixtures::NullableClassQuery.new, '/'])
        )
      end

      it 'refuses a union with a class in the query string' do
        assert_match(
          /`near:` comes from the query string, which can't carry BootFixtures::Todo, a class\./,
          refusal([BootFixtures::UnionQuery.new, '/'])
        )
      end

      it 'refuses an array of arrays in the query string' do
        assert_match(
          /`grid:` comes from the query string, which can't carry an array of arrays\./,
          refusal([BootFixtures::NestedArrayQuery.new, '/'])
        )
      end

      it "refuses a return type that can't be read, with carets under the method's name" do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::HashReturn.new, '/'])
          BootFixtures::HashReturn#index (GET /)
            The return type can't be read: Skyward API doesn't read Hash[Symbol, untyped]. Use Hash[String, T] (only String keys are supported) instead.

              #{at.call('HashReturn', 'def ')}
              def index = {}
                  ^^^^^
        MESSAGE
      end

      it "refuses a return type that can't be read with no excerpt, for a method with no def to point at" do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::DefinedHashReturn.new, '/'])
          BootFixtures::DefinedHashReturn#index (GET /)
            The return type can't be read: Skyward API doesn't read Hash[Symbol, untyped]. Use Hash[String, T] (only String keys are supported) instead.
        MESSAGE
      end

      it 'labels an RBS error from reading the signature, indenting its excerpt and suggestion' do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::MisspeltSignature.new, '/'])
          BootFixtures::MisspeltSignature#show (GET /:id)
            Can't read the RBS signatures: Could not find Integr

              #{excerpt_header.call('sig/boot_fixtures.rbs', 'class MisspeltSignature ', 'def ')}
              def show: (id: Integr) -> Todo
                             ^^^^^^
            Did you mean Integer?
        MESSAGE
      end

      it 'labels a type the reader refuses outright' do
        assert_equal "BootFixtures::SelfReferring#index (GET /)\n  " \
                     "Can't read BootFixtures::Node: it refers to itself through " \
                     'BootFixtures::Node -> BootFixtures::Node',
                     refusal([BootFixtures::SelfReferring.new, '/'])
      end

      it 'takes a keyword named in the path from the path' do
        assert_equal [keyword(:id, :path, true, integer)], endpoint(boot([todos, '/']), :show).keywords
      end

      it 'takes body: from the body, with any readable type' do
        body = types::Record.new(
          fields: [types::Field.new(name: :title, type: types::Scalar.new(name: :string), required: true)]
        )

        assert_equal [keyword(:body, :body, true, body)], endpoint(boot([todos, '/']), :create, 'POST').keywords
      end

      it "takes any other keyword from the query string, in the method's order, required or not" do
        expected = [
          keyword(:done, :query, false, types::Nullable.new(type: types::Scalar.new(name: :bool))),
          keyword(:tags, :query, false, types::ArrayOf.new(type: types::Enum.new(symbols: %i[low high])))
        ]

        assert_equal expected, endpoint(boot([todos, '/']), :index).keywords
      end

      it 'takes no keyword for a block parameter' do
        assert_empty endpoint(boot([BootFixtures::Blocking.new, '/']), :index).keywords
      end

      it 'records each member of a union return type' do
        assert_equal [todo, types::Enum.new(symbols: [:gone])], endpoint(boot([todos, '/']), :show).returns
      end

      it 'records each member of a nullable return type, nil among them' do
        expected = [todo, types::Enum.new(symbols: [:gone]), types::Literal.new(value: nil)]

        assert_equal expected, endpoint(boot([todos, '/']), :destroy, 'DELETE').returns
      end

      it 'records any other return type as its only member' do
        assert_equal [types::ArrayOf.new(type: todo)], endpoint(boot([todos, '/']), :index).returns
      end

      it 'records each member of a union a type alias names' do
        assert_equal [integer, types::Scalar.new(name: :string)],
                     endpoint(boot([BootFixtures::TypeAliased.new, '/']), :either).returns
      end

      it 'records each member of a nullable type an alias names, nil among them' do
        assert_equal [integer, types::Literal.new(value: nil)],
                     endpoint(boot([BootFixtures::TypeAliased.new, '/']), :maybe).returns
      end

      it "compiles the keywords into the endpoint's inputs, reading a body up to max_body_size" do
        inputs = endpoint(boot([todos, '/']), :create, 'POST').inputs
        env = { 'CONTENT_TYPE' => 'application/json', 'rack.input' => StringIO.new('{"title":"Ship it"}') }

        assert_equal :content_too_large, inputs.call(env, {})
      end
    end

    describe 'response values in the return type' do
      let(:responding) { boot([BootFixtures::Responding.new, '/']) }

      def response(klass) = Skyward::API::Routing::Router::Response.new(klass:)

      it "refuses a Created without the type of its value, with carets under the method's name" do
        assert_equal <<~MESSAGE.chomp, refusal([BootFixtures::CreatedBare.new, '/'])
          BootFixtures::CreatedBare#create (POST /)
            The return type can't be read: Skyward API doesn't read Skyward::API::Responses::Created. Use Skyward::API::Responses::Created[T] instead.

              #{at.call('CreatedBare', 'def ')}
              def create = created({})
                  ^^^^^^
        MESSAGE
      end

      it 'refuses an Events without the type of its events' do
        assert_match(
          /doesn't read Skyward::API::Responses::Events\. Use Skyward::API::Responses::Events\[T\] instead\./,
          refusal([BootFixtures::EventsBare.new, '/'])
        )
      end

      describe 'a Rack triple' do
        let(:racking) { boot([BootFixtures::Racking.new, '/']) }

        it 'records Skyward::API::rack as a Rack triple, among the other members' do
          expected = [todo, response(Skyward::API::Responses::NotFound), Skyward::API::Routing::Router::Rack.new]

          assert_equal expected, endpoint(racking, :download).returns
        end

        it 'records the tuple Skyward::API::rack names as a Rack triple' do
          assert_equal [Skyward::API::Routing::Router::Rack.new], endpoint(racking, :written).returns
        end

        it 'records that tuple with only String header values as a Rack triple' do
          assert_equal [Skyward::API::Routing::Router::Rack.new], endpoint(racking, :single_valued).returns
        end
      end

      it "refuses a Created whose value's type can't be read" do
        assert_match(
          /The return type can't be read: Skyward API doesn't read Hash\[Symbol, untyped\]\./,
          refusal([BootFixtures::CreatedHash.new, '/'])
        )
      end

      it 'records each response value of a nullable union, nil among them' do
        expected = [
          response(Skyward::API::Responses::NoContent),
          response(Skyward::API::Responses::Conflict),
          response(Skyward::API::Responses::Unprocessable),
          types::Literal.new(value: nil)
        ]

        assert_equal expected, endpoint(responding, :destroy, 'DELETE').returns
      end

      it 'records a response value as its class' do
        assert_equal [todo, response(Skyward::API::Responses::NotFound)], endpoint(responding, :show).returns
      end

      describe 'a stream' do
        let(:streaming) { boot([BootFixtures::Streaming.new, '/']) }

        it 'records Events[T] with the type of its events' do
          assert_equal [Skyward::API::Routing::Router::Events.new(type: todo),
                        response(Skyward::API::Responses::NotFound)],
                       endpoint(streaming, :events).returns
        end

        it 'records Bytes' do
          assert_equal [Skyward::API::Routing::Router::Bytes.new], endpoint(streaming, :export).returns
        end
      end

      it 'records Created[T] with the type of its value' do
        assert_equal [Skyward::API::Routing::Router::Created.new(type: todo)],
                     endpoint(responding, :create, 'POST').returns
      end
    end

    it "compiles a serializer for the return type, whose errors start with the route's label" do
      assert_raises_with_message(
        Skyward::API::ReturnTypeError,
        "BootFixtures::Todos#show (GET /:id) returned nil, which isn't BootFixtures::Todo | :gone"
      ) do
        endpoint(boot([todos, '/']), :show).serializer.call(nil)
      end
    end

    describe 'strict:' do
      it 'refuses every endpoint with no signature, each with its label' do
        message = refusal(
          [todos, '/todos'], [BootFixtures::Unsigned.new, '/'], [BootFixtures::UnsignedMethod.new, '/'], strict: true
        )

        assert_equal "BootFixtures::Unsigned#greet (GET /:name)\n  " \
                     'It has no RBS signature, but strict: true refuses an untyped endpoint. ' \
                     "Annotate it and run rbs-inline, or check `signatures:`.\n" \
                     "BootFixtures::UnsignedMethod#index (GET /)\n  " \
                     'It has no RBS signature, but strict: true refuses an untyped endpoint. ' \
                     'Annotate it and run rbs-inline, or check `signatures:`.',
                     message
      end

      it 'names each keyword and return type a signature leaves untyped, but not request:' do
        assert_equal "BootFixtures::Inlined#greet (GET /:name)\n  " \
                     'Its signature leaves `name:`, `shout:` and the return type untyped, ' \
                     'but strict: true refuses an untyped endpoint. Give each a type.',
                     refusal([BootFixtures::Inlined.new, '/'], strict: true)
      end

      it 'names a single untyped keyword' do
        assert_match(
          /leaves `id:` untyped, but strict: true refuses an untyped endpoint\. Give it a type\.\z/,
          refusal([BootFixtures::UntypedKeyword.new, '/'], strict: true)
        )
      end

      it 'names a keyword typed untyped?' do
        assert_match(/leaves `limit:` untyped/, refusal([BootFixtures::NullableUntypedKeyword.new, '/'], strict: true))
      end

      it 'names each provided keyword a signature leaves untyped, nullable or not' do
        providers = { current_user:, visitor: BootFixtures::Visitor.new }

        assert_equal "BootFixtures::UntypedProvided#index (GET /)\n  " \
                     'Its signature leaves `current_user:` and `visitor:` untyped, ' \
                     'but strict: true refuses an untyped endpoint. Give each a type.',
                     refusal([BootFixtures::UntypedProvided.new, '/'], providers:, strict: true)
      end

      it 'boots endpoints whose keywords and return type are typed' do
        assert_equal 5, boot([todos, '/todos'], strict: true).size
      end

      it 'boots an endpoint whose provider has no signature' do
        assert_equal 2, boot([authenticated, '/'], providers: { current_user:, tenant: }, strict: true).size
      end

      it 'boots untyped inside a type, as in Array[untyped]' do
        assert_equal 1, boot([BootFixtures::NestedUntyped.new, '/'], strict: true).size
      end

      describe 'with SKYWARD_STRICT in env:' do
        it "leaves strict: as it is when it's anything else" do
          assert_equal 1, boot([BootFixtures::Unsigned.new, '/'], env: { 'SKYWARD_STRICT' => 'true' }).size
        end

        it "refuses an untyped endpoint when it's 1, whatever strict: says" do
          assert_match(
            /It has no RBS signature/,
            refusal([BootFixtures::Unsigned.new, '/'], env: { 'SKYWARD_STRICT' => '1' })
          )
        end
      end
    end
  end
end
