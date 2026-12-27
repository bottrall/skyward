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
    assert_equal [Skyward::API::Responses::NoContent, headers, true], fields(api.send(:no_content, headers:), :headers)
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
    assert_equal [Skyward::API::Responses::Unprocessable, 'Bad', headers, true],
                 fields(api.send(:unprocessable, 'Bad', headers:), :detail, :headers)
  end

  it "#redirect makes a frozen Redirect, with a 303 unless it's given a status" do
    made = [api.send(:redirect, '/todos'), api.send(:redirect, '/todos/1', status: 301, headers:)]

    assert_equal(
      [[Skyward::API::Responses::Redirect, '/todos', 303, {}, true],
       [Skyward::API::Responses::Redirect, '/todos/1', 301, headers, true]],
      made.map { |value| fields(value, :to, :status, :headers) }
    )
  end

  it '#cookie writes a set-cookie value with the attributes it is given' do
    assert_equal 'session=abc; Path=/admin; Secure; HttpOnly; SameSite=Strict',
                 api.send(:cookie, 'session', 'abc', path: '/admin')
  end
end
