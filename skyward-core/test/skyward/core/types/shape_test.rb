# frozen_string_literal: true

require 'test_helper'

describe Skyward::Core::Types::Shape do
  let(:shape) { Object.new.extend(Skyward::Core::Types::Shape) }

  describe '#fields' do
    it 'is empty until fields are added' do
      assert_empty shape.fields
    end

    it 'is the fields added, in order' do
      title, done = %i[title done].map do |name|
        Skyward::Core::Types::Fields.build(name, :string, description: 'A field.')
      end
      [title, done].each { |field| shape.__send__(:add_fields, [field]) }

      assert_equal [title, done], shape.fields
    end
  end
end
