# frozen_string_literal: true

# rbs_inline: enabled

class Todos::API < Skyward::API
  description 'Things to do, and the satisfaction of ticking them off.'

  NewTodo = Skyward.data do
    pick Todos::Record, :title, :priority, :due_on, :list_id
  end

  Filters = Skyward.data do
    field :done, nullable(:boolean), description: 'Only done, or only open, todos.'
    field :limit, :integer, description: 'How many to return.', default: 50, range: 1..200
  end

  # @rbs @todos: singleton(Todos::Service)

  # @rbs todos: singleton(Todos::Service)
  # @rbs return: void
  def initialize(todos:)
    super()
    @todos = todos
  end

  get '/', query: Filters, returns: [Todos::Record], summary: 'List todos, newest first.'
  def index(done:, limit:) = @todos.list(done:, limit:)

  get '/:id', returns: Todos::Record, or: :not_found, summary: 'Fetch a single todo.'
  def show(id:) = @todos.find(id.to_i) || not_found

  post '/', body: NewTodo, returns: created(Todos::Record), or: %i[not_found unprocessable], summary: 'Create a todo.'
  def create(body:)
    todo = @todos.create(**body.to_h)
    case todo
    when Todos::Record then created todo
    when :no_such_list then not_found "List #{body.list_id} doesn't exist"
    else unprocessable 'A title needs 1 to 200 characters'
    end
  end

  post(
    '/:id/complete',
    returns: Todos::Record,
    or: :not_found,
    summary: 'Mark a todo as done.',
    description: "Marking a todo that's already done is fine: it stays done, and the response is the same."
  )
  def complete(id:) = @todos.complete(id.to_i) || not_found

  delete '/:id', returns: :no_content, or: :not_found, summary: 'Delete a todo.'
  def destroy(id:) = @todos.delete(id.to_i).zero? ? not_found : no_content
end
