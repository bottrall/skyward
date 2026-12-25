# frozen_string_literal: true

require 'test_helper'

describe Skyward::API::Endpoints::Helpers do
  let(:api) { Class.new(Skyward::API).new }
  let(:headers) { { 'location' => '/todos/1' } }

  def fields(value, *names) = [value.class, *names.map { |name| value.public_send(name) }, value.frozen?]

  it "keeps the helpers private, so a route can't name one" do
    helpers = %i[
      created no_content bad_request unauthorized forbidden not_found conflict unprocessable redirect cookie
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

    it 'refuses a same_site other than :strict or :lax' do
      assert_raises_with_message(ArgumentError, "A cookie's same_site must be :strict or :lax, not :none") do
        cookie('session', 'abc', same_site: :none)
      end
    end

    it 'is Secure, HttpOnly, SameSite=Strict and for the whole host, until the browser closes' do
      assert_equal '__Host-session=abc; Path=/; Secure; HttpOnly; SameSite=Strict', cookie('__Host-session', 'abc')
    end

    it "lasts the max_age it's given" do
      assert_equal 'session=; Path=/; Max-Age=0; Secure; HttpOnly; SameSite=Strict', cookie('session', '', max_age: 0)
    end

    it 'is SameSite=Lax given same_site: :lax' do
      assert_equal 'session=abc; Path=/; Secure; HttpOnly; SameSite=Lax', cookie('session', 'abc', same_site: :lax)
    end

    it 'encodes a value so that Request#cookies reads it back' do
      value = "a b+c=/%20; Domain=example.com, \"é\"\r\n"
      pair = cookie('session', value).split('; ').first
      request = Skyward::API::Request.new({ 'skyward.request_id' => 'abc-123', 'HTTP_COOKIE' => pair })

      assert_equal({ 'session' => value }, request.cookies)
    end
  end
end
