# frozen_string_literal: true

class Skyward::ORM::Adapters::SQLite::DecimalSum
  # @rbs @total: BigDecimal?

  # @rbs return: void
  def initialize
    @total = nil
  end

  # @rbs value: String | Integer | Float | nil
  # @rbs return: void
  def step(value)
    return if value.nil?

    if value.is_a?(Float)
      raise ArgumentError,
            "decimal_sum adds exact decimals, not #{value} (Float). SQLite's arithmetic on a BigDecimal column " \
            'returns a Float, so sum the column itself.'
    end

    @total = (@total || BigDecimal(0)) + BigDecimal(value)
  end

  # @rbs return: String?
  def finalize
    total = @total
    Skyward::ORM::Adapters.decimal_text(total) if total
  end
end
