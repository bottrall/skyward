# frozen_string_literal: true

module Skyward::ORM::Adapters
  extend self

  SCHEMES = {
    'postgres' => PostgreSQL,
    'postgresql' => PostgreSQL,
    'sqlite' => SQLite
  }.freeze #: Hash[String, Skyward::ORM::_Adapter]

  SCHEME = /\A[a-z][a-z0-9+.-]*\z/i #: Regexp

  ISO_DATE = /\A(\d{4})-(\d{2})-(\d{2})\z/ #: Regexp

  # @rbs url: String
  # @rbs schemes: Hash[String, Skyward::ORM::_Adapter]
  # @rbs requirer: ^(String) -> void
  # @rbs return: [Skyward::ORM::_Adapter, String]
  def resolve(url, schemes:, requirer:)
    scheme, location = url.split('://', 2)
    adapter = schemes[scheme.to_s] if location
    unless adapter && location
      raise Skyward::Core::BootError,
            unsupported((scheme if location && scheme.to_s.match?(SCHEME)), schemes)
    end

    begin
      requirer.call(adapter.driver)
    rescue LoadError
      raise Skyward::Core::BootError,
            "Skyward ORM needs the #{adapter.driver} gem to connect to a #{scheme}:// URL. " \
            "Add `gem \"#{adapter.driver}\"` to your Gemfile."
    end
    [adapter, location]
  end

  # @rbs adapter: Skyward::ORM::_Adapter
  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs value: untyped
  # @rbs return: untyped
  def decode(adapter, column, value)
    source = "->(value) { #{adapter.decoding(column, 'value')} }"
    instance_eval(source, __FILE__, __LINE__).call(value)
  end

  # @rbs column: Skyward::ORM::Tables::Column
  # @rbs value: String
  # @rbs return: String
  def listed(column, value)
    branches = column.union.map do |member|
      stored = member.is_a?(Symbol) ? member.name : member
      "when #{stored.inspect} then (#{member.inspect}).freeze"
    end
    type = Skyward::Core::Types.written(Skyward::Core::Types::Enum.new(values: column.union))
    expected = ".#{column.name} is #{type}, but the database holds "
    "case #{value} #{branches.join(' ')} " \
      "else raise(::TypeError, \"\#{self}\" #{expected.inspect} \"\#{#{value}.inspect}\") end"
  end

  # @rbs decimal: BigDecimal
  # @rbs return: String
  def decimal_text(decimal) = (decimal.zero? ? BigDecimal(0) : decimal).to_s('F')

  # @rbs text: String
  # @rbs return: BigDecimal?
  def read_decimal(text)
    number = BigDecimal(text, exception: false)
    number unless number&.nan?
  end

  # @rbs text: String
  # @rbs return: Date
  def read_date(text)
    return Date.iso8601(text) unless ISO_DATE.match?(text)

    Date.new(text.byteslice(0, 4).to_i, text.byteslice(5, 2).to_i, text.byteslice(8, 2).to_i)
  end

  private

  # @rbs scheme: String?
  # @rbs schemes: Hash[String, Skyward::ORM::_Adapter]
  # @rbs return: String
  def unsupported(scheme, schemes)
    url = scheme ? "a #{scheme}:// URL" : 'a URL with no scheme'
    suggestion = Skyward::Core::Diagnostics::Suggestion.closest(scheme, schemes.keys) if scheme
    hint = " Did you mean #{suggestion}://?" if suggestion
    "Skyward ORM can't connect to #{url}. It connects to #{schemes.keys.map do |key|
      "#{key}://"
    end.join(', ')} URLs.#{hint}"
  end
end
