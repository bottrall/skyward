# frozen_string_literal: true

require 'test_helper'

describe Skyward::Core::Signatures::Declarers do
  describe '#declarations' do
    it 'is what each declarer declares when asked, in order' do
      declarers = Skyward::Core::Signatures::Declarers.new
      string, integer = [String, Integer].map do |klass|
        Skyward::Core::Signatures::Declaration.new(klass:, body: [])
      end
      declared = [string]
      declarers.add(-> { declared })
      declarers.add(-> { [] })
      declared << integer

      assert_equal [string, integer], declarers.declarations
    end
  end
end
