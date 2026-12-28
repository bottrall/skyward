# frozen_string_literal: true

class DiagnosticsFixtures
  def show(todo_id:, limit: 10) = [todo_id, limit]

  def index = nil

  def create(
    title:,
    priority: :normal
  )
    [title, priority]
  end

  def routes
    get '/:id', to: :show
    index :lsit_id
    get '/café/:id', to: :show
    clear
  end
end
