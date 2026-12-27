# frozen_string_literal: true

require 'test_helper'

describe Skyward::API::Endpoints::Helpers do
  let(:api) { Class.new(Skyward::API).new }
  let(:headers) { { 'location' => '/todos/1' } }
  let(:block) { ->(_stream) {} }

  def fields(value, *names) = [value.class, *names.map { |name| value.public_send(name) }, value.frozen?]

  it "keeps the helpers private, so a route can't name one" do
    helpers = %i[
      created no_content stream_events stream_bytes bad_request unauthorized forbidden not_found conflict
      unprocessable redirect cookie
    ]

    assert_empty Skyward::API.public_instance_methods & helpers
  end

  it '#created wraps a value in a frozen Created' do
    assert_equal [Skyward::API::Responses::Created, :todo, headers, true],
                 fields(api.send(:created, :todo, headers:), :value, :headers)
  end

  it '#no_content makes a frozen NoContent' do
    assert_equal [Skyward::API::Responses::NoContent, {}, true], fields(api.send(:no_content), :headers)
  end

  it '#stream_events makes a frozen Events that keeps its block' do
    assert_equal [Skyward::API::Responses::Events, block, headers, true],
                 fields(api.send(:stream_events, headers:, &block), :block, :headers)
  end

  it '#stream_bytes makes a frozen Bytes of a content type that keeps its block' do
    assert_equal [Skyward::API::Responses::Bytes, 'text/csv', block, {}, true],
                 fields(api.send(:stream_bytes, 'text/csv', &block), :content_type, :block, :headers)
  end

  it '#bad_request, #unauthorized and #forbidden make a frozen problem' do
    made = [api.send(:bad_request, 'Bad', headers:), api.send(:unauthorized, 'Sign in first'),
            api.send(:forbidden, 'No')]

    assert_equal(
      [[Skyward::API::Responses::BadRequest, 'Bad', headers, true],
       [Skyward::API::Responses::Unauthorized, 'Sign in first', {}, true],
       [Skyward::API::Responses::Forbidden, 'No', {}, true]],
      made.map { |value| fields(value, :detail, :headers) }
    )
  end

  it "#not_found makes a frozen NotFound, with no detail unless it's given" do
    found = [api.send(:not_found), api.send(:not_found, 'Todo 42 does not exist', headers:)]

    assert_equal(
      [[Skyward::API::Responses::NotFound, nil, {}, true],
       [Skyward::API::Responses::NotFound, 'Todo 42 does not exist', headers, true]],
      found.map { |value| fields(value, :detail, :headers) }
    )
  end

  it '#conflict makes a frozen Conflict' do
    assert_equal [Skyward::API::Responses::Conflict, 'Taken', headers, true],
                 fields(api.send(:conflict, 'Taken', headers:), :detail, :headers)
  end

  it '#unprocessable makes a frozen Unprocessable' do
    assert_equal [Skyward::API::Responses::Unprocessable, 'Bad', {}, true],
                 fields(api.send(:unprocessable, 'Bad'), :detail, :headers)
  end

  it "#redirect makes a frozen Redirect, with a 303 unless it's given a status" do
    made = [api.send(:redirect, '/todos'), api.send(:redirect, '/todos/1', status: 301, headers:)]

    assert_equal(
      [[Skyward::API::Responses::Redirect, '/todos', 303, {}, true],
       [Skyward::API::Responses::Redirect, '/todos/1', 301, headers, true]],
      made.map { |value| fields(value, :to, :status, :headers) }
    )
  end

  describe '#cookie' do
    def cookie(...) = api.send(:cookie, ...)

    it "refuses a name that isn't a token" do
      ['', 'my session', 'a=b', 'a;b', "a\nb", 'é'].each do |name|
        message = "A cookie's name can only have letters, digits and !\#$%&'*+-.^_`|~, not #{name.inspect}"

        assert_raises_with_message(ArgumentError, message) { cookie(name, 'abc') }
      end
    end

    it 'refuses an empty domain, or one with anything but ASCII letters, digits, dots and hyphens' do
      ['', 'example.com; Path=/', "example.com\n", 'é.com'].each do |domain|
        message = "A cookie's domain can only have letters, digits, dots and hyphens, not #{domain.inspect}"

        assert_raises_with_message(ArgumentError, message) { cookie('session', 'abc', domain:) }
      end
    end

    it "refuses a path that doesn't start with /, or has a ; or anything but printable ASCII" do
      ['', 'admin', '/; Domain=example.com', "/\n", '/é'].each do |path|
        message = "A cookie's path must start with / and be printable ASCII without a ;, not #{path.inspect}"

        assert_raises_with_message(ArgumentError, message) { cookie('session', 'abc', path:) }
      end
    end

    it 'refuses a same_site other than :strict, :lax or :none' do
      assert_raises_with_message(ArgumentError, "A cookie's same_site must be :strict, :lax or :none, not :any") do
        cookie('session', 'abc', same_site: :any)
      end
    end

    it 'is Secure, HttpOnly, SameSite=Strict and for the whole host, until the browser closes' do
      assert_equal '__Host-session=abc; Path=/; Secure; HttpOnly; SameSite=Strict', cookie('__Host-session', 'abc')
    end

    it "lasts the max_age it's given" do
      assert_equal 'session=; Path=/; Max-Age=0; Secure; HttpOnly; SameSite=Strict', cookie('session', '', max_age: 0)
    end

    it "lasts until the time it's given, in GMT" do
      expires = Time.new(2027, 1, 1, 9, 30, 0, '+10:00')

      assert_equal 'session=abc; Path=/; Expires=Thu, 31 Dec 2026 23:30:00 GMT; Secure; HttpOnly; SameSite=Strict',
                   cookie('session', 'abc', expires:)
    end

    it "goes to the domain and path it's given" do
      assert_equal 'session=abc; Domain=example.com; Path=/admin; Secure; HttpOnly; SameSite=Strict',
                   cookie('session', 'abc', domain: 'example.com', path: '/admin')
    end

    it 'leaves out Secure given secure: false' do
      assert_equal 'session=abc; Path=/; HttpOnly; SameSite=Strict', cookie('session', 'abc', secure: false)
    end

    it 'leaves out HttpOnly given http_only: false' do
      assert_equal 'session=abc; Path=/; Secure; SameSite=Strict', cookie('session', 'abc', http_only: false)
    end

    it "has the same_site it's given" do
      assert_equal(
        ['session=abc; Path=/; Secure; HttpOnly; SameSite=Lax',
         'session=abc; Path=/; Secure; HttpOnly; SameSite=None'],
        %i[lax none].map { |same_site| cookie('session', 'abc', same_site:) }
      )
    end

    it 'is Partitioned given partitioned: true' do
      assert_equal 'session=abc; Path=/; Secure; HttpOnly; SameSite=Strict; Partitioned',
                   cookie('session', 'abc', partitioned: true)
    end

    it 'encodes a value so that Request#cookies reads it back' do
      value = "a b+c=/%20; Domain=example.com, \"é\"\r\n"
      pair = cookie('session', value).split('; ').first
      request = Skyward::API::Request.new({ 'skyward.request_id' => 'abc-123', 'HTTP_COOKIE' => pair })

      assert_equal({ 'session' => value }, request.cookies)
    end
  end
end
