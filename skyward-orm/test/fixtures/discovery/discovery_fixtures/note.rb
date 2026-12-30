# frozen_string_literal: true

class DiscoveryFixtures::Note < Skyward::ORM::Record
  table :notes

  field :id, :integer, description: 'The id.'
end
