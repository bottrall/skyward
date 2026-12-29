# frozen_string_literal: true

module Skyward::ORM::Migrations::Script
  extend self

  NUMBERED_KEY_TYPES = %i[integer int32 int16].freeze #: Array[Skyward::ORM::Tables::column_type]

  # @rbs changes: Array[Skyward::ORM::Migrations::change]
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: String
  def write(changes, adapter)
    refuse_rebuilding_generated(changes, adapter)
    up = changes.map { |change| up(change, adapter) }.join("\n")
    down = changes.reverse.map { |change| down(change, adapter) }.join
    "#{up}\n-- down\n#{down}"
  end

  private

  # @rbs changes: Array[Skyward::ORM::Migrations::change]
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: void
  def refuse_rebuilding_generated(changes, adapter)
    problems = changes.filter_map do |change|
      case change
      when Skyward::ORM::Migrations::AlterTable
        generated = change.table.columns.filter_map { |column| column.name if column.generated }
        next if generated.empty? || in_place?(change, adapter)

        "Changing table :#{change.table.name} rebuilds it, which would lose its generated " \
          "#{generated.one? ? 'column' : 'columns'} #{generated.join(', ')}. " \
          'Write this migration yourself with `skyward migration --empty`.'
      end
    end
    raise Skyward::Core::BootError, problems.join("\n") unless problems.empty?
  end

  # @rbs change: Skyward::ORM::Migrations::change
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: String
  def up(change, adapter)
    case change
    when Skyward::ORM::Migrations::CreateTable
      klass = change.klass
      "#{create_table(klass, change.columns, adapter, klass.table_name, {}, [])}#{indexes(klass)}"
    else
      return rebuild(change, adapter) unless in_place?(change, adapter)

      change.edits.map { |edit| forward(change, edit, adapter) }.join
    end
  end

  # @rbs change: Skyward::ORM::Migrations::change
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: String
  def down(change, adapter)
    case change
    when Skyward::ORM::Migrations::CreateTable then "DROP TABLE #{quote(change.klass.table_name)};\n"
    else
      return unbuild(change, adapter) unless in_place?(change, adapter)

      change.edits.reverse.map { |edit| backward(change, edit, adapter) }.join
    end
  end

  # @rbs change: Skyward::ORM::Migrations::AlterTable
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: bool
  def in_place?(change, adapter)
    schema = change.klass.schema
    adapter.alters_in_place? || change.edits.all? { |edit| every_database_alters?(schema, edit) }
  end

  # @rbs schema: Skyward::ORM::Tables::Schema
  # @rbs edit: Skyward::ORM::Migrations::edit
  # @rbs return: bool
  def every_database_alters?(schema, edit)
    case edit
    when Skyward::ORM::Migrations::AddColumn
      name = edit.column.name
      !(schema.primary_key == name || schema.uniques.include?([name]) ||
        schema.defaults[name].is_a?(Skyward::ORM::Tables::SQL))
    when Skyward::ORM::Migrations::DropColumn, Skyward::ORM::Migrations::RenameColumn,
         Skyward::ORM::Migrations::AddIndex, Skyward::ORM::Migrations::DropIndex then true
    else false
    end
  end

  # @rbs change: Skyward::ORM::Migrations::AlterTable
  # @rbs edit: Skyward::ORM::Migrations::edit
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: String
  def forward(change, edit, adapter)
    klass = change.klass
    table = klass.table_name
    case edit
    when Skyward::ORM::Migrations::AddColumn then add_column(klass, change.columns, edit.column, adapter)
    when Skyward::ORM::Migrations::DropColumn then drop_column(table, edit.column.name)
    when Skyward::ORM::Migrations::RenameColumn then rename(table, edit.from, edit.to)
    when Skyward::ORM::Migrations::ChangeType then retype(table, edit.column, edit.from, edit.to, adapter)
    when Skyward::ORM::Migrations::ChangeNullable then nullable(table, edit.column, edit.nullable)
    when Skyward::ORM::Migrations::ChangeDefault then default(table, edit.column, edit.to)
    when Skyward::ORM::Migrations::AddConstraint then add_constraint(table, edit.constraint)
    when Skyward::ORM::Migrations::DropConstraint then drop_constraint(table, edit.constraint)
    when Skyward::ORM::Migrations::RenameConstraint then rename_constraint(table, edit.from, edit.to)
    when Skyward::ORM::Migrations::AddIndex then "#{edit.index.definition};\n"
    else "DROP INDEX #{quote(edit.index.name)};\n"
    end
  end

  # @rbs change: Skyward::ORM::Migrations::AlterTable
  # @rbs edit: Skyward::ORM::Migrations::edit
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: String
  def backward(change, edit, adapter)
    table = change.klass.table_name
    case edit
    when Skyward::ORM::Migrations::AddColumn then drop_column(table, edit.column.name)
    when Skyward::ORM::Migrations::DropColumn
      "#{restored(table, edit.column)}ALTER TABLE #{quote(table)} ADD COLUMN #{column(edit.column)};\n"
    when Skyward::ORM::Migrations::RenameColumn then rename(table, edit.to, edit.from)
    when Skyward::ORM::Migrations::ChangeType then retype(table, edit.column, edit.to, edit.from, adapter)
    when Skyward::ORM::Migrations::ChangeNullable then nullable(table, edit.column, !edit.nullable)
    when Skyward::ORM::Migrations::ChangeDefault then default(table, edit.column, edit.from)
    when Skyward::ORM::Migrations::AddConstraint then drop_constraint(table, edit.constraint)
    when Skyward::ORM::Migrations::DropConstraint then add_constraint(table, edit.constraint)
    when Skyward::ORM::Migrations::RenameConstraint then rename_constraint(table, edit.to, edit.from)
    when Skyward::ORM::Migrations::AddIndex then "DROP INDEX #{quote(edit.index.name)};\n"
    else "#{edit.index.definition};\n"
    end
  end

  # @rbs change: Skyward::ORM::Migrations::AlterTable
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: String
  def rebuild(change, adapter)
    klass = change.klass
    table = klass.table_name
    moved = renames(change)
    kept = change.table.columns.to_h { |column| [moved.fetch(column.name, column.name), column] }
    copied = change.columns.select { |column| kept.key?(column.name) }
    todos = change.edits.filter_map do |edit|
      case edit
      when Skyward::ORM::Migrations::AddColumn then needs_default(klass, edit.column)
      when Skyward::ORM::Migrations::ChangeNullable then backfill(table, edit.column) unless edit.nullable
      end
    end
    [
      *todos,
      create_table(klass, change.columns, adapter, :"#{table}_new", kept, change.kept_constraints),
      copy(
        table,
        copied.map(&:name),
        copied.map do |column|
          had = kept.fetch(column.name)
          adapter.conversion(quote(had.name), had.type, adapter.sql_type(column) || had.type)
        end
      ),
      indexes(klass),
      *change.kept_indexes.map { |index| "#{index.definition};\n" }
    ].join
  end

  # @rbs change: Skyward::ORM::Migrations::AlterTable
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: String
  def unbuild(change, adapter)
    had = change.table
    table = had.name
    moved = renames(change)
    current = change.columns.to_h { |column| [column.name, column] }
    copied = had.columns.select { |column| current.key?(moved.fetch(column.name, column.name)) }
    restored = change.edits.filter_map do |edit|
      restored(table, edit.column) if edit.is_a?(Skyward::ORM::Migrations::DropColumn)
    end
    name_width = had.columns.map { |column| quote(column.name).length }.max || 0
    type_width = had.columns.map { |column| column.type.length }.max || 0
    column_lines = had.columns.map do |column|
      "#{quote(column.name).ljust(name_width)}  #{column.type.ljust(type_width)} #{clauses(column)}".rstrip
    end
    lines = column_lines + had.constraints.map { |constraint| table_constraint(constraint) }
    [
      *restored,
      "CREATE TABLE #{quote("#{table}_new")} (\n#{lines.map { |line| "  #{line}" }.join(",\n")}\n);\n",
      copy(
        table,
        copied.map(&:name),
        copied.map do |column|
          name = moved.fetch(column.name, column.name)
          adapter.conversion(quote(name), adapter.sql_type(current.fetch(name)) || column.type, column.type)
        end
      ),
      *had.indexes.map { |index| "#{index.definition};\n" }
    ].join
  end

  # @rbs change: Skyward::ORM::Migrations::AlterTable
  # @rbs return: Hash[Symbol, Symbol]
  def renames(change)
    pairs = change.edits.filter_map do |edit|
      case edit
      when Skyward::ORM::Migrations::RenameColumn then [edit.from, edit.to]
      end
    end #: Array[[Symbol, Symbol]]
    pairs.to_h
  end

  # @rbs table: Symbol
  # @rbs into: Array[Symbol]
  # @rbs from: Array[String]
  # @rbs return: String
  def copy(table, into, from)
    name = quote(table)
    replacement = quote("#{table}_new")
    columns = Skyward::ORM::Statements.quote_list(into)
    "INSERT INTO #{replacement} (#{columns}) SELECT #{from.join(', ')} FROM #{name};\n" \
      "DROP TABLE #{name};\n" \
      "ALTER TABLE #{replacement} RENAME TO #{name};\n"
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs columns: Array[Skyward::ORM::Tables::Column]
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs name: Symbol
  # @rbs kept: Hash[Symbol, Skyward::ORM::Catalog::Column]
  # @rbs undeclared: Array[Skyward::ORM::Catalog::Constraint]
  # @rbs return: String
  def create_table(klass, columns, adapter, name, kept, undeclared)
    schema = klass.schema
    constraints = Skyward::ORM::Migrations::Definitions.constraints(klass, columns)
    name_width = columns.map { |column| quote(column.name).length }.max || 0
    identity = adapter.identity
    type_width = columns.reject { |column| identity && generated?(schema, column) }
                        .filter_map { |column| (adapter.sql_type(column) || kept[column.name]&.type)&.length }
                        .max || 0
    lines = columns.map do |column|
      found = definition(klass, column, adapter, constraints, kept[column.name])
      next [false, todo_type(klass.table_name, column)] unless found

      spec, clauses = found
      [true, "#{quote(column.name).ljust(name_width)}  #{spec.ljust(type_width)} #{clauses}".rstrip]
    end #: Array[[bool, String]]
    multi_column = constraints.reject { |constraint| constraint.columns.one? }
    table_constraints = (multi_column + undeclared).map do |constraint|
      [true, table_constraint(constraint)]
    end #: Array[[bool, String]]
    entries = lines + table_constraints
    last = entries.rindex { |definition, _| definition }
    body = entries.map.with_index do |(definition, text), index|
      "  #{text}#{',' if definition && index != last}\n"
    end
    ["CREATE TABLE #{quote(name)} (\n", *body, ");\n"].join
  end

  # @rbs constraint: Skyward::ORM::Catalog::Constraint
  # @rbs return: String
  def table_constraint(constraint)
    name = constraint.name
    "#{"CONSTRAINT #{quote(name)} " if name}#{constraint.definition}"
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs return: String
  def indexes(klass)
    Skyward::ORM::Migrations::Definitions.indexes(klass).map { |index| "#{index.definition};\n" }.join
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs columns: Array[Skyward::ORM::Tables::Column]
  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: String
  def add_column(klass, columns, column, adapter)
    table = klass.table_name
    constraints = Skyward::ORM::Migrations::Definitions.constraints(klass, columns)
    found = definition(klass, column, adapter, constraints, nil)
    return "#{todo_type(table, column)}\n" unless found

    spec, clauses = found
    "#{needs_default(klass, column)}ALTER TABLE #{quote(table)} " \
      "ADD COLUMN #{"#{quote(column.name)} #{spec} #{clauses}".rstrip};\n"
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs constraints: Array[Skyward::ORM::Catalog::Constraint]
  # @rbs kept: Skyward::ORM::Catalog::Column?
  # @rbs return: [String, String]?
  def definition(klass, column, adapter, constraints, kept)
    typed = adapter.sql_type(column)
    declared = typed ? [typed, column.nullable] : kept && [kept.type, kept.nullable] #: [String, bool]?
    return unless declared

    sql_type, nullable = declared

    name = column.name
    generated = generated?(klass.schema, column)
    default = Skyward::ORM::Migrations::Definitions.default(klass, column, adapter)
    clauses = [
      ('NOT NULL' unless nullable || generated),
      ("DEFAULT #{default}" if default),
      *constraints.filter_map do |constraint|
        Skyward::ORM::Migrations::Definitions.inline(constraint) if constraint.columns == [name]
      end
    ].compact
    [[sql_type, (adapter.identity if generated)].compact.join(' '), clauses.join(' ')]
  end

  # @rbs schema: Skyward::ORM::Tables::Schema
  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs return: bool
  def generated?(schema, column) = schema.primary_key == column.name && NUMBERED_KEY_TYPES.include?(column.type)

  # @rbs column: Skyward::ORM::Catalog::Column
  # @rbs return: String
  def column(column)
    [quote(column.name), (column.type unless column.type.empty?), clauses(column)].compact.join(' ').rstrip
  end

  # @rbs column: Skyward::ORM::Catalog::Column
  # @rbs return: String
  def clauses(column)
    [('NOT NULL' unless column.nullable), ("DEFAULT #{column.default}" if column.default)].compact.join(' ')
  end

  # @rbs name: Symbol | String
  # @rbs return: String
  def quote(name) = Skyward::ORM::Statements.quote(name)

  # @rbs table: Symbol
  # @rbs column: Symbol
  # @rbs return: String
  def drop_column(table, column) = "ALTER TABLE #{quote(table)} DROP COLUMN #{quote(column)};\n"

  # @rbs table: Symbol
  # @rbs column: Symbol
  # @rbs return: String
  def alter_column(table, column) = "ALTER TABLE #{quote(table)} ALTER COLUMN #{quote(column)}"

  # @rbs table: Symbol
  # @rbs from: Symbol
  # @rbs to: Symbol
  # @rbs return: String
  def rename(table, from, to) = "ALTER TABLE #{quote(table)} RENAME COLUMN #{quote(from)} TO #{quote(to)};\n"

  # @rbs table: Symbol
  # @rbs column: Symbol
  # @rbs from: String
  # @rbs to: String
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: String
  def retype(table, column, from, to, adapter)
    "#{alter_column(table, column)} TYPE #{to} USING #{adapter.conversion(quote(column), from, to)};\n"
  end

  # @rbs table: Symbol
  # @rbs column: Symbol
  # @rbs nullable: bool
  # @rbs return: String
  def nullable(table, column, nullable)
    return "#{alter_column(table, column)} DROP NOT NULL;\n" if nullable

    "#{backfill(table, column)}#{alter_column(table, column)} SET NOT NULL;\n"
  end

  # @rbs table: Symbol
  # @rbs column: Symbol
  # @rbs value: String?
  # @rbs return: String
  def default(table, column, value)
    "#{alter_column(table, column)} #{value ? "SET DEFAULT #{value}" : 'DROP DEFAULT'};\n"
  end

  # @rbs table: Symbol
  # @rbs constraint: Skyward::ORM::Catalog::Constraint
  # @rbs return: String
  def add_constraint(table, constraint) = "ALTER TABLE #{quote(table)} ADD #{table_constraint(constraint)};\n"

  # @rbs table: Symbol
  # @rbs constraint: Skyward::ORM::Catalog::Constraint
  # @rbs return: String
  def drop_constraint(table, constraint)
    "ALTER TABLE #{quote(table)} DROP CONSTRAINT #{quote(constraint.name.to_s)};\n"
  end

  # @rbs table: Symbol
  # @rbs from: String
  # @rbs to: String
  # @rbs return: String
  def rename_constraint(table, from, to)
    "ALTER TABLE #{quote(table)} RENAME CONSTRAINT #{quote(from)} TO #{quote(to)};\n"
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs return: String?
  def needs_default(klass, column)
    return if column.nullable || klass.schema.defaults.key?(column.name)

    todo_default(klass.table_name, column.name)
  end

  # @rbs table: Symbol
  # @rbs column: Skyward::ORM::Catalog::Column
  # @rbs return: String
  def restored(table, column)
    "-- #{table}.#{column.name} comes back empty: dropping it lost its data\n" \
      "#{todo_default(table, column.name) unless column.nullable || column.default}"
  end

  # @rbs table: Symbol
  # @rbs column: Symbol
  # @rbs return: String
  def todo_default(table, column) = "-- TODO: #{table}.#{column} needs a DEFAULT for the rows #{table} already has\n"

  # @rbs table: Symbol
  # @rbs column: Symbol
  # @rbs return: String
  def backfill(table, column) = "-- TODO: backfill the NULLs in #{table}.#{column} before it becomes NOT NULL\n"

  # @rbs table: Symbol
  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs return: String
  def todo_type(table, column) = "-- TODO: #{table}.#{column.name} needs a type"
end
