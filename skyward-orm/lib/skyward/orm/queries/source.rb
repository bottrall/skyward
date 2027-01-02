# frozen_string_literal: true

module Skyward::ORM::Queries
  Source = Data.define(
    :table, #: Skyward::ORM::Queries::table
    :alias_name, #: Symbol?
    :definition #: Skyward::ORM::Queries::Plan?
  )
end
