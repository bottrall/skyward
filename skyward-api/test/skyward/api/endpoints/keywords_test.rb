# frozen_string_literal: true

require 'test_helper'

describe Skyward::API::Endpoints::Keywords do
  describe '.of' do
    it "is the method's required and optional keywords, in order" do
      klass = Class.new { def show(_position, id:, limit: 1, **_rest) = [id, limit] }

      assert_equal %i[id limit], Skyward::API::Endpoints::Keywords.of(klass.instance_method(:show))
    end
  end
end
