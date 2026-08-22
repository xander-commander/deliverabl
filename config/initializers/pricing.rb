# The one source of truth for Deliverabl's own prices. Marketing copy, the
# purchase flow, and Step-scoping all read from here instead of hardcoding a
# dollar figure — changing a price later is a one-line change here, not a
# find-and-replace across views and controllers. Historical Purchase rows
# store the amount actually charged, so changing these values never rewrites
# past invoices.
Rails.application.config.x.pricing = ActiveSupport::OrderedOptions.new
Rails.application.config.x.pricing.currency = "usd"
Rails.application.config.x.pricing.build_cents = ENV.fetch("PRICING_BUILD_CENTS", 300_00).to_i
Rails.application.config.x.pricing.step_cents = ENV.fetch("PRICING_STEP_CENTS", 10_00).to_i
Rails.application.config.x.pricing.subscription_cents = ENV.fetch("PRICING_SUBSCRIPTION_CENTS", 30_00).to_i
Rails.application.config.x.pricing.billing_interval = "month"

# Internal AI/compute spending caps — never shown to customers, unrelated to
# what they're charged. These bound how much of Deliverabl's own AI cost a
# single build or Step may consume before Autonomous::RunPhaseJob blocks it
# (see AutonomousBuild#budget_cents/#spent_cents), so a stuck or looping build
# can't run away with real provider spend just because it was paid for.
Rails.application.config.x.pricing.build_budget_cents = ENV.fetch("BUILD_BUDGET_CENTS", 60_00).to_i
Rails.application.config.x.pricing.step_budget_cents = ENV.fetch("STEP_BUDGET_CENTS", 5_00).to_i
