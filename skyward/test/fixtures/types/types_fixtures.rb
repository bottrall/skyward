# frozen_string_literal: true

module TypesFixtures
  class Everything < Skyward::ORM::Record
    table :everythings

    attr_reader :id,
                :count,
                :ratio,
                :amount,
                :title,
                :done,
                :due_on,
                :due_at,
                :priority,
                :status,
                :settings,
                :counts,
                :ratios,
                :amounts,
                :titles,
                :flags,
                :due_ons,
                :due_ats,
                :priorities,
                :statuses,
                :nullable_count,
                :nullable_ratio,
                :nullable_amount,
                :nullable_title,
                :nullable_done,
                :nullable_due_on,
                :nullable_due_at,
                :nullable_priority,
                :nullable_status,
                :nullable_settings,
                :nullable_titles
  end

  class EverythingAPI < Skyward::API
    get '/everythings/:id', to: :show
    post '/everythings', to: :receive

    def initialize(received:)
      super()
      @received = received
    end

    def show(id:) = Everything.find_by(id:) || not_found

    def receive(body:)
      @received.push(body)
      no_content
    end
  end

  class ColumnProbe < Skyward::ORM::Record
    attr_reader :value
  end

  class BodyProbe < Skyward::API
    post '/', to: :echo

    def echo(body:) = body
  end

  Item = Data.define(:id)
  Tag = Data.define(:name)
end
