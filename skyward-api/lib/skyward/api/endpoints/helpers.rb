# frozen_string_literal: true

module Skyward::API::Endpoints::Helpers
  private

  # @rbs [T] (T value, ?headers: Skyward::API::headers) -> Skyward::API::Responses::Created[T]
  def created(value, headers: {}) = Skyward.created(value, headers:)

  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::NoContent
  def no_content(headers: {}) = Skyward.no_content(headers:)

  # @rbs detail: String
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::BadRequest
  def bad_request(detail, headers: {}) = Skyward.bad_request(detail, headers:)

  # @rbs detail: String
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::Unauthorized
  def unauthorized(detail, headers: {}) = Skyward.unauthorized(detail, headers:)

  # @rbs detail: String
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::Forbidden
  def forbidden(detail, headers: {}) = Skyward.forbidden(detail, headers:)

  # @rbs detail: String?
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::NotFound
  def not_found(detail = nil, headers: {}) = Skyward.not_found(detail, headers:)

  # @rbs detail: String
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::Conflict
  def conflict(detail, headers: {}) = Skyward.conflict(detail, headers:)

  # @rbs detail: String
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::Unprocessable
  def unprocessable(detail, headers: {}) = Skyward.unprocessable(detail, headers:)

  # @rbs to: String
  # @rbs status: Integer
  # @rbs headers: Skyward::API::headers
  # @rbs return: Skyward::API::Responses::Redirect
  def redirect(to, status: 303, headers: {}) = Skyward.redirect(to, status:, headers:)

  # @rbs (
  #     String name,
  #     String value,
  #     ?max_age: Integer?,
  #     ?expires: Time?,
  #     ?domain: String?,
  #     ?path: String,
  #     ?secure: bool,
  #     ?http_only: bool,
  #     ?same_site: :strict | :lax | :none,
  #     ?partitioned: bool
  #   ) -> String
  def cookie(...) = Skyward.cookie(...)
end
