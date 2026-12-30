# frozen_string_literal: true

class TodosAPI < Skyward::API
  description 'Things to do, and the satisfaction of ticking them off.'

  Todo = Skyward.data do
    field :id, :integer, description: "The todo's id."
    field :title, :string, description: 'What needs doing.', length: 1..200, example: 'Buy milk'
    field :priority, enum(:low, :normal, :high), description: 'How soon it matters.', default: :normal
    field :due_on, nullable(:date), description: 'The day it should be done by.'
    field :done, :boolean, description: "Whether it's been ticked off."
  end

  NewTodo = Skyward.data do
    pick Todo, :title, :priority, :due_on
  end

  Filters = Skyward.data do
    field :done, nullable(:boolean), description: 'Only done, or only open, todos.'
    field :limit, :integer, description: 'How many to return.', default: 50, range: 1..200
  end

  def initialize(todos:)
    super()
    @todos = todos
  end

  get '/', query: Filters, returns: [Todo], summary: 'List todos, newest first.'
  def index(done:, limit:) = @todos.list(done:, limit:)

  get '/:id', returns: Todo, or: :not_found, summary: 'Fetch a single todo.'
  def show(id:) = @todos.find(id.to_i) || not_found

  post '/', body: NewTodo, returns: created(Todo), summary: 'Create a todo.'
  def create(body:) = created @todos.create(**body.to_h)

  patch '/:id', body: NewTodo.partial, returns: Todo, or: :not_found, summary: 'Change a todo.'
  def update(id:, body:) = @todos.update(id.to_i, **body) || not_found

  delete '/:id', returns: :no_content, or: :not_found, summary: 'Delete a todo.'
  def destroy(id:) = @todos.delete(id.to_i) ? no_content : not_found
end
