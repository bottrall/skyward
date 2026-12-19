# frozen_string_literal: true

module Skyward::ORM::Migrations::Discovery
  extend self

  # @rbs loader: singleton(Zeitwerk::Loader)
  # @rbs return: Array[singleton(Skyward::ORM::Record)]
  def table_classes(loader)
    loader.eager_load_all
    Skyward::ORM::Tables::Loaded.table_classes(Skyward::ORM::Record)
  end
end
