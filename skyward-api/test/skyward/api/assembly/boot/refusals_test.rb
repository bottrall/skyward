# frozen_string_literal: true

require 'test_helper'

describe Skyward::API::Assembly::Boot::Refusals do
  let(:spot) do
    Skyward::Core::Diagnostics::Spot.new(path: 'app.rb', line: 2, text: "get '/'", columns: 5...6)
  end

  describe '.refused' do
    it 'drops the spots that point at nothing' do
      assert_equal [spot], Skyward::API::Assembly::Boot::Refusals.refused('It broke.', spots: [nil, spot]).spots
    end
  end

  describe '.explained' do
    it 'writes the problem under the label' do
      refusal = Skyward::API::Assembly::Boot::Refusals.refused('It broke.', spots: [])

      assert_equal "Todos (GET /)\n  It broke.",
                   Skyward::API::Assembly::Boot::Refusals.explained('Todos (GET /)', refusal)
    end

    it 'writes the excerpt between the problem and the hint' do
      refusal = Skyward::API::Assembly::Boot::Refusals.refused('It broke.', spots: [spot], hint: 'Did you mean `id:`?')

      assert_equal <<~MESSAGE.chomp, Skyward::API::Assembly::Boot::Refusals.explained('Todos (GET /)', refusal)
        Todos (GET /)
          It broke.

            app.rb:2
            get '/'
                 ^
          Did you mean `id:`?
      MESSAGE
    end
  end
end
