# frozen_string_literal: true

class Todo < Skyward::ORM::Record
  table :todos

  attr_reader :id, :title
end
