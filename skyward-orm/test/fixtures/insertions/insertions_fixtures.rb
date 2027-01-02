# frozen_string_literal: true

require_relative '../tables/tables_fixtures'

module InsertionsFixtures
  def self.included(spec)
    spec.class_eval do
      let(:check) { false }
      let(:recording) { TestDatabase::Recording }
      let(:session) { Skyward::ORM::Connection::Session.new }
      let(:milk) do
        TablesFixtures::Todo.new(
          id: 1,
          list_id: 1,
          title: 'Buy milk',
          priority: :normal,
          due_on: nil,
          done: false,
          created_at: Time.utc(2026, 10, 18, 9, 30)
        )
      end

      let(:empty) { TestDatabase.empty }
      let(:connection) do
        types = empty.adapter
        done, created_at = [false, milk.created_at].map do |value|
          Skyward::ORM::Migrations::Definitions.literal(types.encode(value))
        end
        empty.connect.tap do |connection|
          integer = types.sql_type(TestDatabase.column(:integer))
          connection.execute("CREATE TABLE lists (id #{integer} PRIMARY KEY, name TEXT)")
          connection.execute(
            "CREATE TABLE todos (id #{empty.primary_key}, " \
            "list_id #{integer} NOT NULL CONSTRAINT todos_list_id_fkey REFERENCES lists, " \
            'title TEXT NOT NULL CONSTRAINT todos_title_key UNIQUE ' \
            'CONSTRAINT todos_title_check CHECK (length(title) BETWEEN 1 AND 200), ' \
            "priority TEXT NOT NULL DEFAULT 'normal', due_on #{types.sql_type(TestDatabase.column(:date))}, " \
            "done #{types.sql_type(TestDatabase.column(:boolean))} NOT NULL DEFAULT #{done}, " \
            "created_at #{types.sql_type(TestDatabase.column(:time))} NOT NULL DEFAULT #{created_at})"
          )
          connection.execute("INSERT INTO lists VALUES (1, 'Home')")
          connection.execute(
            "CREATE TABLE searches (id #{empty.primary_key}, title TEXT NOT NULL, " \
            'search TEXT NOT NULL GENERATED ALWAYS AS (lower(title)) STORED)'
          )
        end
      end
      let(:sent) { [] }
      let(:violation) do
        empty.violated(
          Skyward::ORM::Violation.new(
            kind: :foreign_key, constraint: 'todos_list_id_fkey', columns: [:list_id], message: nil
          ),
          "INSERT INTO todos (list_id, title) VALUES (9, 'Buy eggs')",
          :todos
        )
      end
      let(:notes) do
        Class.new(Skyward::ORM::Record) do
          table :notes
          field :id, :untyped, description: 'The id.'
        end
      end

      before do
        session.connect(
          Skyward::ORM::Database.new(
            empty.adapter,
            Skyward::ORM::Connection::Pool.new(1, -> { recording.new(connection:, sent:) }),
            empty.adapter.tables(connection),
            check:
          )
        )
      end
    end
  end

  def traced
    yield
    sent
  end

  def insertion(table, **values) = Skyward::ORM::Writes::Insertion.new(table, values, session:)

  def titles = rows(TablesFixtures::Todo).map { |row| [row.title, row.done] }

  def rows(table)
    source = Skyward::ORM::Queries::Source.new(table:, alias_name: nil, definition: nil)
    Skyward::ORM::Query.new(source, session).order(:id).run
  end
end
