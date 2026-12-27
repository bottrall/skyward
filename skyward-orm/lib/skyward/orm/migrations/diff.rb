# frozen_string_literal: true

module Skyward::ORM::Migrations::Diff
  extend self

  ON_DELETE = /\bON\s+DELETE\s+(CASCADE|RESTRICT|SET\s+NULL|SET\s+DEFAULT|NO\s+ACTION)\b/i #: Regexp

  NULL = 'NULL' #: String

  RENAMABLE = %i[foreign_key unique].freeze #: Array[Skyward::ORM::Catalog::constraint_kind]

  NAME = /"(?:[^"]|"")*"|`(?:[^`]|``)*`|\[[^\]]*\]|[\p{L}_][\p{L}\p{N}_$]*/ #: Regexp
  QUALIFIED_NAME = /(?:#{NAME}\s*\.\s*)?#{NAME}/ #: Regexp

  DECLARABLE_INDEX = /
    \A\s*CREATE\s+INDEX\s+(?:IF\s+NOT\s+EXISTS\s+)?#{QUALIFIED_NAME}\s+ON\s+#{QUALIFIED_NAME}\s*(?:USING\s+btree\s*)?
    \(\s*#{NAME}(?:\s*,\s*#{NAME})*\s*\)\s*\z
  /ix #: Regexp

  REFERENCED_COLUMNS = /\bREFERENCES\s+#{QUALIFIED_NAME}\s*(?:\((?<columns>[^)]*)\))?/i #: Regexp

  QUOTED = /\A'((?:[^']|'')*)'\z/ #: Regexp

  BY_VALUE = %i[json array].freeze #: Array[Skyward::ORM::Tables::column_type]

  # @rbs classes: Array[singleton(Skyward::ORM::Record)]
  # @rbs database: Skyward::ORM::Database
  # @rbs rename: ^(Symbol table, Symbol from, Symbol to) -> bool
  # @rbs return: Array[Skyward::ORM::Migrations::change]
  def changes(classes, database, rename)
    classes.each { |klass| Skyward::ORM::Tables::Validation.validate(klass) }
    refuse_shared(classes)
    column_types = database.column_types
    existing = database.tables.to_h { |table| [table.name, table] }
    sorted = classes.sort_by { |klass| klass.table_name.name }
    created = sorted.reject { |klass| existing.key?(klass.table_name) }.map do |klass|
      Skyward::ORM::Migrations::CreateTable.new(klass:, columns: column_types.columns(klass))
    end
    altered = sorted.filter_map do |klass|
      table = existing[klass.table_name]
      altered(klass, column_types.columns(klass), table, database, rename) if table
    end
    parents_first(created) + altered
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs columns: Array[Skyward::ORM::Tables::Column]
  # @rbs table: Skyward::ORM::Catalog::Table
  # @rbs tables: Array[Skyward::ORM::Catalog::Table]
  # @rbs return: [Array[Skyward::ORM::Catalog::Index], Array[Skyward::ORM::Catalog::Constraint]]
  def kept(klass, columns, table, tables)
    wanted = Skyward::ORM::Migrations::Definitions.constraints(klass, columns)
    [
      table.indexes.reject { |index| index.definition.match?(DECLARABLE_INDEX) },
      table.constraints.reject do |constraint|
        declarable?(constraint, tables) || wanted.any? { |want| counterpart?(constraint, want) }
      end
    ]
  end

  private

  # @rbs classes: Array[singleton(Skyward::ORM::Record)]
  # @rbs return: void
  def refuse_shared(classes)
    shared = classes.group_by(&:table_name).select { |_, owners| owners.size > 1 }
    return if shared.empty?

    problems = shared.map do |table, owners|
      sorted = owners.sort_by(&:to_s)
      Skyward::ORM::Tables::Sources.explain(
        "#{sorted.join(' and ')} each declare table :#{table}. Give each table one class.",
        sorted.map { |owner| Skyward::ORM::Tables::Sources.declaration(owner, :table, table) }
      )
    end
    raise Skyward::Core::BootError, Skyward::ORM::Tables::Sources.join(problems)
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs columns: Array[Skyward::ORM::Tables::Column]
  # @rbs table: Skyward::ORM::Catalog::Table
  # @rbs database: Skyward::ORM::Database
  # @rbs rename: ^(Symbol table, Symbol from, Symbol to) -> bool
  # @rbs return: Skyward::ORM::Migrations::AlterTable?
  def altered(klass, columns, table, database, rename)
    adapter = database.adapter
    names = columns.map(&:name)
    had = table.columns.map(&:name)
    added = columns.reject { |column| had.include?(column.name) }
    removed = table.columns.reject { |column| column.generated || names.include?(column.name) }
    renamed = renames(klass.table_name, removed, added, adapter, rename)
    new_columns = added.reject { |column| renamed.value?(column.name) }
    kept_indexes, kept_constraints = kept(klass, columns, table, database.tables)
    compared = table.with(indexes: table.indexes - kept_indexes, constraints: table.constraints - kept_constraints)
    dropped_indexes, added_indexes = indexes(klass, compared, renamed)
    dropped_columns = removed.reject { |column| renamed.key?(column.name) }
    changed_columns = columns.flat_map do |column|
      found = table.columns.find { |kept| renamed.fetch(kept.name, kept.name) == column.name }
      found ? changed(klass, column, found, adapter) : []
    end #: Array[Skyward::ORM::Migrations::edit]
    wanted = Skyward::ORM::Migrations::Definitions.constraints(klass, columns)
    pairs = compared.constraints.map do |constraint|
      [constraint, constraint.with(columns: moved(constraint.columns, renamed))]
    end #: Array[[Skyward::ORM::Catalog::Constraint, Skyward::ORM::Catalog::Constraint]]
    matched = matched(pairs, wanted, table.name, retyped_in_place(changed_columns, adapter), database)
    dropped_constraints, renamed_constraints, added_constraints = constraints(pairs, wanted, matched, new_columns)
    edits = dropped_indexes +
            dropped_constraints +
            dropped_columns.map { |column| Skyward::ORM::Migrations::DropColumn.new(column:) } +
            renamed.map { |from, to| Skyward::ORM::Migrations::RenameColumn.new(from:, to:) } +
            renamed_constraints +
            new_columns.map { |column| Skyward::ORM::Migrations::AddColumn.new(column:) } +
            changed_columns +
            added_constraints +
            added_indexes #: Array[Skyward::ORM::Migrations::edit]
    return if edits.empty?

    Skyward::ORM::Migrations::AlterTable.new(klass:, columns:, table:, edits:, kept_indexes:, kept_constraints:)
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs table: Skyward::ORM::Catalog::Table
  # @rbs renamed: Hash[Symbol, Symbol]
  # @rbs return: [Array[Skyward::ORM::Migrations::edit], Array[Skyward::ORM::Migrations::edit]]
  def indexes(klass, table, renamed)
    wanted = Skyward::ORM::Migrations::Definitions.indexes(klass)
    pairs = table.indexes.map do |index|
      [index, index.with(columns: moved(index.columns, renamed))]
    end #: Array[[Skyward::ORM::Catalog::Index, Skyward::ORM::Catalog::Index]]
    moved = pairs.map(&:last)
    dropped = pairs.reject { |_, index| wanted.any? { |want| same_index?(index, want) } }
    [
      dropped.map { |index, _| Skyward::ORM::Migrations::DropIndex.new(index:) },
      wanted.reject { |want| moved.any? { |index| same_index?(index, want) } }
            .map { |index| Skyward::ORM::Migrations::AddIndex.new(index:) }
    ]
  end

  # @rbs edits: Array[Skyward::ORM::Migrations::edit]
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: Array[Symbol]
  def retyped_in_place(edits, adapter)
    return [] unless adapter.alters_in_place?

    edits.filter_map { |edit| edit.column if edit.is_a?(Skyward::ORM::Migrations::ChangeType) }
  end

  # @rbs pairs: Array[[Skyward::ORM::Catalog::Constraint, Skyward::ORM::Catalog::Constraint]]
  # @rbs wanted: Array[Skyward::ORM::Catalog::Constraint]
  # @rbs table: Symbol
  # @rbs retyped: Array[Symbol]
  # @rbs database: Skyward::ORM::Database
  # @rbs return: Array[[[Skyward::ORM::Catalog::Constraint, Skyward::ORM::Catalog::Constraint], Skyward::ORM::Catalog::Constraint]]
  def matched(pairs, wanted, table, retyped, database)
    pairs.product(wanted).select do |(_, constraint), want|
      next false unless counterpart?(constraint, want)
      next true unless want.kind == :check

      !constraint.columns.intersect?(retyped) &&
        database.same_rule?(table, constraint.definition, want.definition)
    end
  end

  # @rbs pairs: Array[[Skyward::ORM::Catalog::Constraint, Skyward::ORM::Catalog::Constraint]]
  # @rbs wanted: Array[Skyward::ORM::Catalog::Constraint]
  # @rbs matched: Array[[[Skyward::ORM::Catalog::Constraint, Skyward::ORM::Catalog::Constraint], Skyward::ORM::Catalog::Constraint]]
  # @rbs new_columns: Array[Skyward::ORM::Tables::Column]
  # @rbs return: [Array[Skyward::ORM::Migrations::edit], Array[Skyward::ORM::Migrations::edit], Array[Skyward::ORM::Migrations::edit]]
  def constraints(pairs, wanted, matched, new_columns)
    unmatched = pairs - matched.map(&:first)
    missing = wanted - matched.map(&:last)
    renames = missing.filter_map do |want|
      from = unmatched.find { |_, constraint| renamed?(constraint, want) }&.first&.name
      to = want.name
      Skyward::ORM::Migrations::RenameConstraint.new(from:, to:) if from && to
    end
    dropped = unmatched.reject { |constraint, _| renames.any? { |rename| rename.from == constraint.name } }
    added = missing.reject do |want|
      renames.any? { |rename| rename.to == want.name } || on_new_column?(want, new_columns)
    end
    [
      dropped.map { |constraint, _| Skyward::ORM::Migrations::DropConstraint.new(constraint:) },
      renames,
      added.map { |constraint| Skyward::ORM::Migrations::AddConstraint.new(constraint:) }
    ]
  end

  # @rbs table: Symbol
  # @rbs removed: Array[Skyward::ORM::Catalog::Column]
  # @rbs added: Array[Skyward::ORM::Tables::Column]
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs rename: ^(Symbol table, Symbol from, Symbol to) -> bool
  # @rbs return: Hash[Symbol, Symbol]
  def renames(table, removed, added, adapter, rename)
    none = {} #: Hash[Symbol, Symbol]
    removed.reduce(none) do |renamed, gone|
      to = added.find do |column|
        !renamed.value?(column.name) && adapter.compatible?(column, gone.type) &&
          rename.call(table, gone.name, column.name)
      end
      to ? renamed.merge(gone.name => to.name) : renamed
    end
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs had: Skyward::ORM::Catalog::Column
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: Array[Skyward::ORM::Migrations::edit]
  def changed(klass, column, had, adapter)
    name = column.name
    sql_type = adapter.sql_type(column)
    retyped = sql_type unless adapter.compatible?(column, had.type)
    cleared, compared = retyped ? [had.default, nil] : [nil, had.default]
    default = Skyward::ORM::Migrations::Definitions.default(klass, column, adapter)
    wanted = adapter.catalog_default(default || NULL)
    redefaulted = !had.generated && !same_default?(column, compared || NULL, wanted, adapter)
    renulled = sql_type && had.nullable != column.nullable
    [
      (Skyward::ORM::Migrations::ChangeDefault.new(column: name, from: cleared, to: nil) if cleared),
      (Skyward::ORM::Migrations::ChangeType.new(column: name, from: had.type, to: retyped) if retyped),
      (Skyward::ORM::Migrations::ChangeDefault.new(column: name, from: compared, to: default) if redefaulted),
      (Skyward::ORM::Migrations::ChangeNullable.new(column: name, nullable: column.nullable) if renulled)
    ].compact
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs had: String
  # @rbs wanted: String
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: bool
  def same_default?(column, had, wanted, adapter)
    return true if had == wanted
    return false unless BY_VALUE.include?(column.type)

    decoded = value(column, had, adapter)
    !decoded.nil? && decoded == value(column, wanted, adapter)
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs default: String
  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs return: [untyped]?
  def value(column, default, adapter)
    text = default[QUOTED, 1]
    [adapter.decode(column, text.gsub("''", "'"))] if text
  rescue JSON::ParserError, ArgumentError, TypeError
    nil
  end

  # @rbs had: Skyward::ORM::Catalog::Constraint
  # @rbs wanted: Skyward::ORM::Catalog::Constraint
  # @rbs return: bool
  def counterpart?(had, wanted)
    return false unless had.kind == wanted.kind

    case had.name
    when nil then alike?(had, wanted)
    when wanted.name then had.kind == :check || alike?(had, wanted)
    else false
    end
  end

  # @rbs had: Skyward::ORM::Catalog::Constraint
  # @rbs wanted: Skyward::ORM::Catalog::Constraint
  # @rbs return: bool
  def renamed?(had, wanted) = RENAMABLE.include?(had.kind) && had.kind == wanted.kind && alike?(had, wanted)

  # @rbs had: Skyward::ORM::Catalog::Constraint
  # @rbs wanted: Skyward::ORM::Catalog::Constraint
  # @rbs return: bool
  def alike?(had, wanted)
    had.columns == wanted.columns && had.references == wanted.references && on_delete(had) == on_delete(wanted)
  end

  # @rbs constraint: Skyward::ORM::Catalog::Constraint
  # @rbs return: String
  def on_delete(constraint)
    action = constraint.definition[ON_DELETE, 1]
    action ? action.upcase.gsub(/\s+/, ' ') : 'NO ACTION'
  end

  # @rbs had: Skyward::ORM::Catalog::Index
  # @rbs wanted: Skyward::ORM::Catalog::Index
  # @rbs return: bool
  def same_index?(had, wanted) = had.columns == wanted.columns

  # @rbs constraint: Skyward::ORM::Catalog::Constraint
  # @rbs tables: Array[Skyward::ORM::Catalog::Table]
  # @rbs return: bool
  def declarable?(constraint, tables)
    case constraint.kind
    when :primary_key, :unique then true
    when :check then constraint.columns.one?
    else constraint.columns.one? && to_primary_key?(constraint, tables)
    end
  end

  # @rbs constraint: Skyward::ORM::Catalog::Constraint
  # @rbs tables: Array[Skyward::ORM::Catalog::Table]
  # @rbs return: bool
  def to_primary_key?(constraint, tables)
    named = constraint.definition[REFERENCED_COLUMNS, :columns]
    return true unless named

    parent = tables.find { |table| table.name == constraint.references }
    key = parent&.constraints&.find { |candidate| candidate.kind == :primary_key }
    names = named.scan(NAME) #: Array[String]
    names.map { |name| name.delete('"`[]').to_sym } == key&.columns
  end

  # @rbs constraint: Skyward::ORM::Catalog::Constraint
  # @rbs added: Array[Skyward::ORM::Tables::Column]
  # @rbs return: bool
  def on_new_column?(constraint, added)
    constraint.columns.one? && added.any? { |column| column.name == constraint.columns.fetch(0) }
  end

  # @rbs columns: Array[Symbol]
  # @rbs renamed: Hash[Symbol, Symbol]
  # @rbs return: Array[Symbol]
  def moved(columns, renamed) = columns.map { |column| renamed.fetch(column, column) }

  # @rbs pending: Array[Skyward::ORM::Migrations::CreateTable]
  # @rbs placed: Array[Skyward::ORM::Migrations::CreateTable]
  # @rbs return: Array[Skyward::ORM::Migrations::CreateTable]
  def parents_first(pending, placed = [])
    return placed if pending.empty?

    waiting = pending.map { |change| change.klass.table_name }
    ready = pending.find do |change|
      parents(change.klass).none? { |parent| parent != change.klass.table_name && waiting.include?(parent) }
    end
    following = ready || pending.fetch(0)
    parents_first(pending - [following], [*placed, following])
  end

  # @rbs klass: singleton(Skyward::ORM::Record)
  # @rbs return: Array[Symbol]
  def parents(klass) = klass.schema.references.map { |reference| reference.table.table_name }
end
