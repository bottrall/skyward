# frozen_string_literal: true

class HealthAPI < Skyward::API
  description 'Whether the app is up, for load balancers and uptime checks.'

  Health = Skyward.data do
    field :status, enum(:ok), description: 'Always ok: an app that is down answers nothing.'
  end

  get '/up', returns: Health, summary: 'Report that the app is up.'
  def show = Health.new(status: :ok)
end
