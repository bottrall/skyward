# frozen_string_literal: true

module Skyward::ORM::Queries
  Plan = Data.define(
    :source, #: Skyward::ORM::Queries::Source
    :joins, #: Array[Skyward::ORM::Queries::Clauses::Join]
    :row, #: Class
    :expressions, #: Hash[Symbol, Skyward::ORM::Queries::Terms::term]
    :distinct, #: bool
    :conditions, #: Array[Skyward::ORM::Queries::Terms::term]
    :orders, #: Array[Skyward::ORM::Queries::Terms::Ordering]
    :groups, #: Array[Skyward::ORM::Queries::Terms::term]
    :having, #: Array[Skyward::ORM::Queries::Terms::term]
    :limit, #: Integer | Symbol | Skyward::ORM::Queries::Terms::Bound | nil
    :offset, #: Integer | Symbol | Skyward::ORM::Queries::Terms::Bound | nil
    :ctes #: Array[[Symbol, Skyward::ORM::Queries::Plan]]
  )
end
