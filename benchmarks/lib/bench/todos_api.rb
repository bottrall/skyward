# frozen_string_literal: true

# rbs_inline: enabled

class Bench::TodosAPI < Skyward::API
  Todo = Skyward.data do
    field :id, :integer, description: "The todo's id."
    field :title, :string, description: 'What needs doing.'
    field :done, :boolean, description: "Whether it's been ticked off."
    field :due_on, nullable(:date), description: 'The day it should be done by.'
    field :tags, [:string], description: 'What it goes under.'
  end

  NewTodo = Skyward.data do
    pick Todo, :title, :done, :due_on, :tags
  end

  List = Skyward.data do
    field :total, :integer, description: 'How many todos there are.'
    field :todos, [Todo], description: 'The todos.'
  end

  # @rbs @todos: Hash[Integer, Todo]

  # @rbs todos: Hash[Integer, Todo]
  # @rbs return: void
  def initialize(todos:)
    super()
    @todos = todos
  end

  get '/', returns: List
  def list = List.new(total: @todos.size, todos: @todos.values)

  get '/:id', returns: Todo, or: :not_found
  def show(id:) = @todos[id.to_i] || not_found

  post '/', body: NewTodo, returns: created(Todo)
  def create(body:) = created(Todo.new(id: @todos.size + 1, **body.to_h))
end
