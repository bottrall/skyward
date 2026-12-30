# frozen_string_literal: true

module TypesFixtures
  class Everything < Skyward::ORM::Record
    table :everythings

    field :id, :integer, description: 'An integer key.'
    field :count, :integer, description: 'An integer.'
    field :small, :int32, description: 'A 32-bit integer.'
    field :tiny, :int16, description: 'A 16-bit integer.'
    field :ratio, :float, description: 'A float.'
    field :amount, :decimal, description: 'A decimal.'
    field :title, :string, description: 'A string.'
    field :token, :uuid, description: 'A UUID.'
    field :contents, :bytes, description: 'Some bytes.'
    field :done, :boolean, description: 'A boolean.'
    field :due_on, :date, description: 'A date.'
    field :due_at, :time, description: 'A time.'
    field :priority, enum(:low, :high), description: 'An enum of Symbols.'
    field :status, enum('on hold', "it's done"), description: 'An enum of Strings.'
    field :payments_a_year, enum(12, 24, 26, 52), description: 'An enum of Integers.'
    field :settings, :json, description: 'An object.'
    field :counts, [:integer], description: 'Integers.'
    field :ratios, [:float], description: 'Floats.'
    field :amounts, [:decimal], description: 'Decimals.'
    field :titles, [:string], description: 'Strings.'
    field :flags, [:boolean], description: 'Booleans.'
    field :due_ons, [:date], description: 'Dates.'
    field :due_ats, [:time], description: 'Times.'
    field :priorities, [enum(:low, :high)], description: 'Symbols of an enum.'
    field :statuses, [enum('on hold', "it's done")], description: 'Strings of an enum.'
    field :payment_options, [enum(12, 24, 26, 52)], description: 'Integers of an enum.'
    field :nullable_count, nullable(:integer), description: 'An integer or null.'
    field :nullable_ratio, nullable(:float), description: 'A float or null.'
    field :nullable_amount, nullable(:decimal), description: 'A decimal or null.'
    field :nullable_title, nullable(:string), description: 'A string or null.'
    field :nullable_token, nullable(:uuid), description: 'A UUID or null.'
    field :nullable_contents, nullable(:bytes), description: 'Some bytes or null.'
    field :nullable_done, nullable(:boolean), description: 'A boolean or null.'
    field :nullable_due_on, nullable(:date), description: 'A date or null.'
    field :nullable_due_at, nullable(:time), description: 'A time or null.'
    field :nullable_priority, nullable(enum(:low, :high)), description: 'An enum of Symbols or null.'
    field :nullable_status, nullable(enum('on hold', "it's done")), description: 'An enum of Strings or null.'
    field :nullable_payments_a_year, nullable(enum(12, 24, 26, 52)), description: 'An enum of Integers or null.'
    field :nullable_settings, nullable(:json), description: 'An object or null.'
    field :nullable_titles, nullable([:string]), description: 'Strings or null.'
  end

  class EverythingAPI < Skyward::API
    def initialize(received:)
      super()
      @received = received
    end

    get '/everythings/:id', returns: Everything, or: :not_found
    def show(id:) = Everything.find_by(id: id.to_i) || not_found

    post '/everythings', body: Everything, returns: :no_content
    def receive(body:)
      @received.push(body)
      no_content
    end
  end

  Item = Skyward.data do
    field :id, :integer, description: 'The ID.'
  end
end
