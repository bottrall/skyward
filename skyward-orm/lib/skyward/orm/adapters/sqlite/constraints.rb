# frozen_string_literal: true

module Skyward::ORM::Adapters::SQLite::Constraints
  extend self

  # @rbs!
  #   type token = [Symbol, String, Integer, Integer]

  TOKEN = Regexp.union(
    %r{\s+|--[^\n]*|/\*.*?\*/}m,
    /"(?:[^"]|"")*"|`(?:[^`]|``)*`|\[[^\]]*\]/,
    /'(?:[^']|'')*'/,
    /[\p{L}_][\p{L}\p{N}_$]*/,
    /./m
  ) #: Regexp

  DEPTH = { open: 1, close: -1 }.freeze #: Hash[Symbol, Integer]

  NAMES = %i[word name].freeze #: Array[Symbol]

  TABLE_CONSTRAINTS = %w[CONSTRAINT PRIMARY UNIQUE CHECK FOREIGN].freeze #: Array[String]

  KINDS = {
    'PRIMARY' => :primary_key,
    'UNIQUE' => :unique,
    'CHECK' => :check,
    'FOREIGN' => :foreign_key,
    'REFERENCES' => :foreign_key
  }.freeze #: Hash[String, Skyward::ORM::Catalog::constraint_kind]

  COLUMN_CLAUSES = %w[
    CONSTRAINT PRIMARY NOT NULL UNIQUE CHECK DEFAULT COLLATE REFERENCES GENERATED AS
  ].freeze #: Array[String]

  SET_TO = %w[NULL DEFAULT].freeze #: Array[String]

  # @rbs sql: String
  # @rbs columns: Array[Symbol]
  # @rbs return: Array[Skyward::ORM::Catalog::Constraint]
  def read(sql, columns) = definitions(sql).flat_map { |definition| constraints(sql, definition, columns) }

  # @rbs sql: String
  # @rbs return: Hash[Symbol, String]
  def generated(sql)
    definitions(sql).filter_map do |definition|
      tokens = definition.map(&:first)
      as = definition.each_index.find do |index|
        index.positive? && definition.fetch(index).last.zero? && word(tokens.fetch(index)) == 'AS'
      end
      next unless as

      [tokens.fetch(0)[1].to_sym, text(sql, inside_first_parentheses(definition.drop(as + 1)))]
    end.to_h
  end

  # @rbs sql: String
  # @rbs return: Hash[Symbol, String]
  def collations(sql)
    definitions(sql).filter_map do |definition|
      collate = definition.index { |token, depth| depth.zero? && word(token) == 'COLLATE' }
      [definition.fetch(0).first[1].to_sym, definition.fetch(collate + 1).first[1]] if collate
    end.to_h
  end

  # @rbs had: String
  # @rbs wanted: String
  # @rbs return: bool
  def same_tokens?(had, wanted)
    before = tokens(had)
    after = tokens(wanted)
    before.size == after.size && before.each_with_index.all? { |token, index| same_token?(token, after.fetch(index)) }
  end

  private

  # @rbs one: token
  # @rbs other: token
  # @rbs return: bool
  def same_token?(one, other)
    return one.take(2) == other.take(2) unless [one.first, other.first].include?(:word)

    one[1].downcase(:ascii) == other[1].downcase(:ascii)
  end

  # @rbs sql: String
  # @rbs return: Array[token]
  def tokens(sql)
    texts = sql.scan(TOKEN) #: Array[String]
    starts = texts.each_with_object([0]) { |text, offsets| offsets << (offsets.fetch(-1) + text.length) }
    texts.each_with_index.filter_map { |text, index| token(text, starts.fetch(index)) }
  end

  # @rbs sql: String
  # @rbs return: Array[Array[[token, Integer]]]
  def definitions(sql)
    body = tokens(sql).drop_while { |token| token.first != :open }.drop(1)
    depths = body.each_with_object([0]) { |token, levels| levels << (levels.fetch(-1) + DEPTH.fetch(token.first, 0)) }
    paired = body.map.with_index { |token, index| [token, depths.fetch(index)] } #: Array[[token, Integer]]
    paired.take_while { |token, depth| !(depth.zero? && token.first == :close) }
          .chunk { |token, depth| depth.zero? && token.first == :comma ? :_separator : true }
          .map { |_, definition| definition }
  end

  # @rbs text: String
  # @rbs start: Integer
  # @rbs return: token?
  def token(text, start)
    finish = start + text.length
    case text
    when %r{\A(?:\s|--|/\*)} then nil
    when /\A"/ then [:name, text[1...-1].to_s.gsub('""', '"'), start, finish]
    when /\A`/ then [:name, text[1...-1].to_s.gsub('``', '`'), start, finish]
    when /\A\[/ then [:name, text[1...-1].to_s, start, finish]
    when /\A'/ then [:string, text, start, finish]
    when '(' then [:open, text, start, finish]
    when ')' then [:close, text, start, finish]
    when ',' then [:comma, text, start, finish]
    when /\A[\p{L}_]/ then [:word, text, start, finish]
    else [:other, text, start, finish]
    end
  end

  # @rbs sql: String
  # @rbs definition: Array[[token, Integer]]
  # @rbs columns: Array[Symbol]
  # @rbs return: Array[Skyward::ORM::Catalog::Constraint]
  def constraints(sql, definition, columns)
    tokens = definition.map(&:first)
    first = tokens.fetch(0)
    column = first[1].to_sym unless TABLE_CONSTRAINTS.include?(word(first))
    definition.each_with_index.filter_map do |(token, depth), index|
      kind = KINDS[word(token).to_s] if depth.zero?
      references_of_foreign_key = column.nil? && word(token) == 'REFERENCES'
      next if kind.nil? || references_of_foreign_key

      Skyward::ORM::Catalog::Constraint.new(
        name: (tokens.fetch(index - 1)[1] if index > 1 && word(tokens.fetch(index - 2)) == 'CONSTRAINT'),
        kind:,
        columns: column ? [column] : mentioned(inside_first_parentheses(definition.drop(index + 1)), columns),
        references: (referenced(tokens.drop(index)) if kind == :foreign_key),
        definition: if column
                      as_table_constraint(sql, kind, column, definition.drop(index))
                    else
                      text(sql, tokens.drop(index))
                    end
      )
    end
  end

  # @rbs sql: String
  # @rbs kind: Skyward::ORM::Catalog::constraint_kind
  # @rbs column: Symbol
  # @rbs rest: Array[[token, Integer]]
  # @rbs return: String
  def as_table_constraint(sql, kind, column, rest)
    name = Skyward::ORM::Statements.quote(column)
    case kind
    when :primary_key then "PRIMARY KEY (#{name})"
    when :unique then "UNIQUE (#{name})"
    when :check then text(sql, until_next_clause(rest))
    else "FOREIGN KEY (#{name}) #{text(sql, until_next_clause(rest))}"
    end
  end

  # @rbs rest: Array[[token, Integer]]
  # @rbs return: Array[token]
  def until_next_clause(rest)
    tokens = rest.map(&:first)
    ending = rest.each_index.find do |index|
      next false if index.zero? || rest.fetch(index).last.positive?

      clause = word(tokens.fetch(index))
      following = tokens[index + 1]
      set_action = SET_TO.include?(clause) && word(tokens.fetch(index - 1)) == 'SET'
      not_deferrable = clause == 'NOT' && following && word(following) == 'DEFERRABLE'
      COLUMN_CLAUSES.include?(clause.to_s) && !set_action && !not_deferrable
    end
    tokens.take(ending || tokens.size)
  end

  # @rbs sql: String
  # @rbs tokens: Array[token]
  # @rbs return: String
  def text(sql, tokens)
    _, _, start, = tokens.fetch(0)
    _, _, _, finish = tokens.fetch(-1)
    sql[start...finish].to_s
  end

  # @rbs token: token
  # @rbs return: String?
  def word(token) = (token[1].upcase if token.first == :word)

  # @rbs rest: Array[[token, Integer]]
  # @rbs return: Array[token]
  def inside_first_parentheses(rest)
    opened = rest.drop_while { |token, _| token.first != :open }.drop(1)
    opened.take_while { |_, depth| depth.positive? }.map(&:first)[0...-1] || []
  end

  # @rbs tokens: Array[token]
  # @rbs columns: Array[Symbol]
  # @rbs return: Array[Symbol]
  def mentioned(tokens, columns)
    tokens.filter_map do |kind, text|
      columns.find { |column| column.name.casecmp?(text) } if NAMES.include?(kind)
    end.uniq
  end

  # @rbs tokens: Array[token]
  # @rbs return: Symbol
  def referenced(tokens) = tokens.drop_while { |token| word(token) != 'REFERENCES' }.fetch(1)[1].to_sym
end
