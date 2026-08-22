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
