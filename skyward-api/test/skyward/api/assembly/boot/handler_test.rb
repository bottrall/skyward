# frozen_string_literal: true

require 'test_helper'

describe Skyward::API::Assembly::Boot::Handler do
  filters = Skyward.data do
    field :limit, :integer, description: 'How many to return.', default: 50
  end

  def api(&) = Class.new(Skyward::API, &)

  def input(name, source)
    Skyward::API::Routing::Router::Keyword.new(name:, source:, type: Skyward::Core::Types.read(:string), field: nil)
  end

  def pointed(spots) = spots.map { |spot| spot.text[spot.columns] }

  def problem(klass, inputs = [], provided: [])
    refusal = Skyward::API::Assembly::Boot::Handler.problem(klass, klass.routes.fetch(0), inputs, provided)
    [refusal.problem, pointed(refusal.spots), refusal.hint]
  end

  describe '.problem' do
    it 'refuses a private method, saying to move both above private' do
      klass = api do
        private

        get '/', returns: :no_content
        def index = no_content
      end

      assert_equal ['`index`, the method under it, is private. Move both above `private`.', ['index'], nil],
                   problem(klass)
    end

    it 'refuses a protected method, saying to move both above protected' do
      klass = api do
        protected

        get '/', returns: :no_content
        def index = no_content
      end

      assert_equal '`index`, the method under it, is protected. Move both above `protected`.', problem(klass).first
    end

    it 'refuses a method that takes a positional argument, with carets under its parameters' do
      klass = api do
        get '/:id', returns: :no_content
        def show(id) = (no_content if id)
      end

      assert_equal(
        [
          'The method takes positional arguments or **rest, but Skyward API passes only named keywords. ' \
          'Take each input as a keyword, such as `id:`.',
          ['id'],
          nil
        ],
        problem(klass, [input(:id, :path)])
      )
    end

    it 'refuses a method that takes **rest' do
      klass = api do
        get '/', returns: :no_content
        def index(**filters) = (no_content if filters)
      end

      assert_equal ['**filters'], problem(klass).fetch(1)
    end

    it 'refuses a path parameter with the name of a keyword Skyward API fills itself, with carets under it' do
      klass = api do
        get '/:request', returns: :no_content
        def show(request:) = (no_content if request)
      end

      assert_equal(
        [
          "The route has a path parameter :request, but `request:` is Skyward API's own keyword. Rename it.",
          [':request'],
          nil
        ],
        problem(klass, [input(:request, :path)])
      )
    end

    it 'refuses a query field with the name of a keyword Skyward API fills itself' do
      klass = api do
        get '/', returns: :no_content
        def index(body:) = (no_content if body)
      end

      assert_equal "The route's query: has a field body, but `body:` is Skyward API's own keyword. Rename it.",
                   problem(klass, [input(:body, :query)]).first
    end

    it "refuses a query field that's a path parameter too, with carets under it" do
      klass = api do
        get '/:limit', query: filters, returns: :no_content
        def index(limit:) = (no_content if limit)
      end

      assert_equal(
        [
          'The route has a path parameter :limit, and its query: has a field with that name, ' \
          "so `limit:` can't be both. Rename one of them.",
          [':limit'],
          nil
        ],
        problem(klass, [input(:limit, :path), input(:limit, :query)])
      )
    end

    it 'refuses a path parameter used twice' do
      klass = api do
        get '/:id/:id', returns: :no_content
        def show(id:) = (no_content if id)
      end

      assert_equal "The route has a path parameter :id, and another with that name, so `id:` can't be both. " \
                   'Rename one of them.',
                   problem(klass, [input(:id, :path), input(:id, :path)]).first
    end

    it "refuses a path parameter that's provided too, with carets under it" do
      klass = api do
        get '/:user', returns: :no_content
        def show(user:) = (no_content if user)
      end

      assert_equal(
        [
          'The route has a path parameter :user, but :user is provided too, so `user:` can\'t be both. ' \
          'Rename one of them.',
          [':user'],
          nil
        ],
        problem(klass, [input(:user, :path)], provided: [:user])
      )
    end

    it "refuses a query field that's provided too" do
      klass = api do
        get '/', query: filters, returns: :no_content
        def index(limit:) = (no_content if limit)
      end

      assert_equal(
        [
          "The route's query: has a field limit, but :limit is provided too, so `limit:` can't be both. " \
          'Rename one of them.',
          [],
          nil
        ],
        problem(klass, [input(:limit, :query)], provided: [:limit])
      )
    end

    it 'refuses a keyword nothing fills, suggesting the closest input the method leaves out' do
      klass = api do
        get '/:id', returns: :no_content
        def show(idd:) = (no_content if idd)
      end

      assert_equal(
        [
          "The method takes `idd:`, but nothing fills it: it isn't in the path or query:, and isn't provided. " \
          'Declare it, or remove it.',
          ['idd:'],
          'Did you mean `id:`?'
        ],
        problem(klass, [input(:id, :path)])
      )
    end

    it 'suggests nothing for a keyword close to no input' do
      klass = api do
        get '/', returns: :no_content
        def index(archived: nil) = (no_content if archived)
      end

      assert_nil problem(klass).last
    end

    it "refuses a path parameter the method has no keyword for, with carets under the method's name" do
      klass = api do
        get '/:id', returns: :no_content
        def show = no_content
      end

      assert_equal(
        [
          'The route has a path parameter :id, but the method has no `id:` keyword. Add `id:` to the method.',
          ['show'],
          nil
        ],
        problem(klass, [input(:id, :path)])
      )
    end

    it 'refuses a body the method has no keyword for' do
      klass = api do
        post '/', body: :string, returns: :no_content
        def create = no_content
      end

      assert_equal 'The route takes a body:, but the method has no `body:` keyword. Add `body:` to the method.',
                   problem(klass, [input(:body, :body)]).first
    end

    it 'refuses a default for a query field' do
      klass = api do
        get '/', query: filters, returns: :no_content
        def index(limit: 50) = (no_content if limit)
      end

      assert_equal(
        [
          '`limit:` has a default in the method, which never applies, since every request fills it. ' \
          "Move it to the field's default:.",
          ['limit: 50'],
          nil
        ],
        problem(klass, [input(:limit, :query)])
      )
    end

    it 'refuses a default for a path parameter' do
      klass = api do
        get '/:id', returns: :no_content
        def show(id: nil) = (no_content if id)
      end

      assert_equal '`id:` has a default in the method, which never applies, since every request fills it. Remove it.',
                   problem(klass, [input(:id, :path)]).first
    end

    it "refuses a default for a keyword that's provided" do
      klass = api do
        get '/', returns: :no_content
        def index(user: nil) = (no_content if user)
      end

      assert_equal '`user:` has a default in the method, which never applies, since every request fills it. Remove it.',
                   problem(klass, provided: %i[user]).first
    end

    it 'takes a method whose keywords are its inputs, what it asks for and request:' do
      klass = api do
        get '/:id', returns: :no_content
        def show(id:, user:, request:, &) = (no_content if id && user && request)
      end

      assert_nil Skyward::API::Assembly::Boot::Handler.problem(
        klass, klass.routes.fetch(0), [input(:id, :path)], %i[user tenant]
      )
    end
  end
end
