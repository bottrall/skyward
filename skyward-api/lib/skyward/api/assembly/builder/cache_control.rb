# frozen_string_literal: true

module Skyward::API::Assembly::Builder::CacheControl
  extend self

  # @rbs!
  #   type directives = {
  #     ?public: bool,
  #     ?private: bool,
  #     ?no_cache: bool,
  #     ?no_store: bool,
  #     ?no_transform: bool,
  #     ?must_revalidate: bool,
  #     ?proxy_revalidate: bool,
  #     ?immutable: bool,
  #     ?max_age: Integer,
  #     ?s_maxage: Integer,
  #     ?stale_while_revalidate: Integer,
  #     ?stale_if_error: Integer
  #   }

  FLAGS = %i[
    public private no_cache no_store no_transform must_revalidate proxy_revalidate immutable
  ].freeze #: Array[Symbol]

  SECONDS = %i[max_age s_maxage stale_while_revalidate stale_if_error].freeze #: Array[Symbol]

  INERT = [false, 0].freeze #: Array[bool | Integer]

  CONTRADICTIONS = {
    private: %i[public s_maxage],
    no_store: [:public, :immutable, *SECONDS],
    no_cache: [:immutable, *SECONDS],
    must_revalidate: %i[stale_while_revalidate stale_if_error]
  }.freeze #: Hash[Symbol, Array[Symbol]]

  # @rbs directives: Hash[Symbol, Object]
  # @rbs return: String
  def header(directives)
    directives.reject { |_, value| value == false }.map do |name, value|
      directive = name.to_s.tr('_', '-')
      FLAGS.include?(name) ? directive : "#{directive}=#{value}"
    end.join(', ')
  end

  # @rbs directives: Hash[Symbol, Object]
  # @rbs return: String?
  def problem(directives)
    invalid = directives.lazy.filter_map { |name, value| invalid(name, value) }.first
    return invalid if invalid
    return 'it has no directives. Leave cache_control: out for no-cache.' if directives.values.all?(false)

    contradiction(directives.reject { |_, value| INERT.include?(value) }.keys)
  end

  private

  # @rbs name: Symbol
  # @rbs value: Object
  # @rbs return: String?
  def invalid(name, value)
    if FLAGS.include?(name)
      "#{name}: takes true or false, not #{value.inspect}." unless [true, false].include?(value)
    elsif SECONDS.include?(name)
      "#{name}: takes a whole number of seconds, not #{value.inspect}." unless value.is_a?(Integer) && !value.negative?
    else
      unknown(name)
    end
  end

  # @rbs name: Symbol
  # @rbs return: String
  def unknown(name)
    names = FLAGS + SECONDS
    closest = Skyward::Core::Diagnostics::Suggestion.closest(name.to_s, names.map(&:to_s))
    problem = "#{name.inspect} isn't a directive it takes, which are #{names.join(', ')}."
    [problem, ("Did you mean #{closest}:?" if closest)].compact.join("\n  ")
  end

  # @rbs names: Array[Symbol]
  # @rbs return: String?
  def contradiction(names)
    CONTRADICTIONS.slice(*names).lazy.filter_map do |name, contradicted|
      other = (names & contradicted).first
      "#{name}: contradicts #{other}:. Keep only one of them." if other
    end.first
  end
end
