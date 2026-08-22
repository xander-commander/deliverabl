module Ai
  # Turns raw token counts into an internal cost estimate in cents, so every
  # AiGeneration row can be compared against what Deliverabl actually charged
  # for the build/Step it belongs to. This is Deliverabl's own cost accounting
  # (see admin economics reporting) — it is never shown to customers and never
  # drives what they're charged, which stays fixed at config.x.pricing's flat
  # per-build/per-Step amounts regardless of how much a given run actually cost.
  #
  # Rates are $/1M tokens, deliberately centralized here rather than scattered
  # per call site, so they can be corrected as real provider invoices come in
  # without touching any of the services that call Ai::Cost.calculate.
  module Cost
    RATES_PER_MILLION_TOKENS_CENTS = {
      "gpt-4.1" => { input: 200, output: 800 },
      "gpt-5.6-terra" => { input: 500, output: 1_500 },
      "claude-sonnet-5" => { input: 300, output: 1_500 }
    }.freeze

    DEFAULT_RATE = { input: 300, output: 1_500 }.freeze

    def self.calculate(model:, input_tokens:, output_tokens:)
      rate = RATES_PER_MILLION_TOKENS_CENTS.fetch(model.to_s, DEFAULT_RATE)
      input_cost = (input_tokens.to_i * rate.fetch(:input)) / 1_000_000.0
      output_cost = (output_tokens.to_i * rate.fetch(:output)) / 1_000_000.0
      (input_cost + output_cost).round
    end
  end
end
