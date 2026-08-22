require "test_helper"

class Ai::CostTest < ActiveSupport::TestCase
  test "calculates cost in cents from a known model's per-million-token rate" do
    cost = Ai::Cost.calculate(model: "gpt-4.1", input_tokens: 1_000_000, output_tokens: 1_000_000)

    rate = Ai::Cost::RATES_PER_MILLION_TOKENS_CENTS.fetch("gpt-4.1")
    assert_equal rate[:input] + rate[:output], cost
  end

  test "falls back to a default rate for an unrecognized model instead of raising" do
    cost = Ai::Cost.calculate(model: "some-future-model", input_tokens: 1_000_000, output_tokens: 0)

    assert_equal Ai::Cost::DEFAULT_RATE[:input], cost
  end

  test "rounds to the nearest cent and handles zero tokens" do
    assert_equal 0, Ai::Cost.calculate(model: "gpt-4.1", input_tokens: 0, output_tokens: 0)
    assert_kind_of Integer, Ai::Cost.calculate(model: "gpt-4.1", input_tokens: 1, output_tokens: 1)
  end
end
