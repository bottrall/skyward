# frozen_string_literal: true

module Skyward::ORM::Migrations
  AlterTable = Data.define(
    :klass, #: singleton(Skyward::ORM::Record)
    :columns, #: Array[Skyward::ORM::Tables::Column]
    :table, #: Skyward::ORM::Catalog::Table
    :edits, #: Array[edit]
    :kept_indexes, #: Array[Skyward::ORM::Catalog::Index]
    :kept_constraints #: Array[Skyward::ORM::Catalog::Constraint]
  )
end
