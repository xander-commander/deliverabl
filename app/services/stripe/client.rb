require "net/http"
require "json"
require "openssl"

module Stripe
  # Raw Net::HTTP wrapper around Stripe's REST API, matching the house style of
  # Github::Client — no `stripe` gem dependency. Runs entirely against whichever
  # API key is configured; during this phase that's always a Stripe **test-mode**
  # key (see config/initializers/stripe.rb), so nothing here talks to real money.
  # Going live later is only ever a key swap, never a code change.
  #
  # Stripe's v1 API is form-encoded (not JSON) on the way in, JSON on the way out.
  class Client
    API_URL = "https://api.stripe.com/v1"

    class Error < StandardError; end
    class ConfigurationError < Error; end
    class SignatureVerificationError < Error; end

    def initialize(config: Rails.application.config.x.stripe)
      @config = config
    end

    def configured?
      config.secret_key.present?
    end

    # One Checkout Session covering both the one-time build charge and the
    # recurring monthly subscription — Stripe supports mixing a one-time and a
    # recurring price in the same `mode: "subscription"` session, which is what
    # lets the customer pay both in a single action (see the plan's "combined
    # checkout" decision).
    def create_build_checkout_session(customer_email:, success_url:, cancel_url:, product_name:, product_amount_cents:, subscription_name:, subscription_amount_cents:, interval:, currency:, metadata: {})
      request(:post, "/checkout/sessions", {
        mode: "subscription",
        customer_email: customer_email,
        success_url: success_url,
        cancel_url: cancel_url,
        line_items: [
          { quantity: 1, price_data: { currency: currency, unit_amount: product_amount_cents, product_data: { name: product_name } } },
          { quantity: 1, price_data: { currency: currency, unit_amount: subscription_amount_cents, product_data: { name: subscription_name }, recurring: { interval: interval } } }
        ],
        metadata: metadata
      })
    end

    # A single one-time charge — used for an approved Step (fix/feature/design/test).
    def create_step_checkout_session(customer_email:, success_url:, cancel_url:, product_name:, amount_cents:, currency:, metadata: {})
      request(:post, "/checkout/sessions", {
        mode: "payment",
        customer_email: customer_email,
        success_url: success_url,
        cancel_url: cancel_url,
        line_items: [
          { quantity: 1, price_data: { currency: currency, unit_amount: amount_cents, product_data: { name: product_name } } }
        ],
        metadata: metadata
      })
    end

    def retrieve_checkout_session(session_id)
      request(:get, "/checkout/sessions/#{escape(session_id)}")
    end

    def retrieve_subscription(subscription_id)
      request(:get, "/subscriptions/#{escape(subscription_id)}")
    end

    # cancel_at_period_end, not immediate deletion — access continues through
    # the already-paid-for billing period, matching the Terms of Use.
    def cancel_subscription_at_period_end(subscription_id)
      request(:post, "/subscriptions/#{escape(subscription_id)}", cancel_at_period_end: true)
    end

    # Verifies a webhook payload against Stripe's signature scheme
    # (`Stripe-Signature: t=<timestamp>,v1=<hmac>`) and returns the parsed event
    # hash. Raises SignatureVerificationError on any mismatch — callers must
    # never act on an event whose signature didn't verify.
    def construct_event(payload:, signature_header:)
      raise ConfigurationError, "Stripe is not configured yet." if config.webhook_secret.blank?

      timestamp, expected_signature = parse_signature_header(signature_header)
      signed_payload = "#{timestamp}.#{payload}"
      computed_signature = OpenSSL::HMAC.hexdigest("SHA256", config.webhook_secret, signed_payload)
      unless expected_signature && ActiveSupport::SecurityUtils.secure_compare(computed_signature, expected_signature)
        raise SignatureVerificationError, "Stripe webhook signature did not match."
      end

      JSON.parse(payload)
    rescue JSON::ParserError
      raise Error, "Stripe sent an unreadable webhook payload."
    end

    private

    attr_reader :config

    def parse_signature_header(header)
      parts = header.to_s.split(",").filter_map { |part| part.split("=", 2) if part.include?("=") }.to_h
      [ parts["t"], parts["v1"] ]
    end

    def request(method, path, body = nil)
      ensure_configured!
      uri = URI("#{API_URL}#{path}")
      http_request = Net::HTTP.const_get(method.to_s.capitalize).new(uri)
      http_request["Authorization"] = "Bearer #{config.secret_key}"
      http_request.body = URI.encode_www_form(flatten_params(body)) if body
      http_request["Content-Type"] = "application/x-www-form-urlencoded" if body
      response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 15) { |http| http.request(http_request) }
      parse_response(response)
    rescue SocketError, Timeout::Error, Errno::ECONNREFUSED
      raise Error, "Stripe is unavailable right now. Please try again."
    end

    def ensure_configured!
      raise ConfigurationError, "Stripe is not configured yet." unless configured?
    end

    def escape(value)
      ERB::Util.url_encode(value.to_s)
    end

    # Stripe's form-encoded API expects nested hashes/arrays as bracketed keys,
    # e.g. line_items[0][price_data][unit_amount]=300 — this walks any nested
    # Hash/Array into that flat key=>value form.
    def flatten_params(value, prefix = nil)
      case value
      when Hash
        value.flat_map { |key, nested| flatten_params(nested, prefix ? "#{prefix}[#{key}]" : key.to_s) }
      when Array
        value.each_with_index.flat_map { |nested, index| flatten_params(nested, "#{prefix}[#{index}]") }
      else
        [ [ prefix, value ] ]
      end
    end

    def parse_response(response)
      body = response.body.present? ? JSON.parse(response.body) : {}
      case response.code.to_i
      when 200..299 then body
      when 401 then raise Error, "Stripe rejected our API key. Reconfigure Stripe and try again."
      else raise Error, body.dig("error", "message").presence || "Stripe could not complete that request (#{response.code})."
      end
    rescue JSON::ParserError
      raise Error, "Stripe returned an unexpected response. Please try again."
    end
  end
end
