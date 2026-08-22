require "test_helper"

class Stripe::ClientTest < ActiveSupport::TestCase
  FakeHttp = Struct.new(:responses, :requests) do
    def request(req)
      self.requests ||= []
      requests << req
      responses.shift
    end
  end

  def json_response(code, body)
    response = { 200 => Net::HTTPOK, 401 => Net::HTTPUnauthorized, 402 => Net::HTTPPaymentRequired }.fetch(code).new("1.1", code.to_s, "")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, JSON.generate(body))
    response
  end

  def with_http(*responses)
    http = FakeHttp.new(responses)
    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **, &block| block.call(http) }
    yield http
  ensure
    Net::HTTP.define_singleton_method(:start, original_start)
  end

  FakeConfig = Struct.new(:secret_key, :publishable_key, :webhook_secret)

  def client(config: FakeConfig.new("sk_test_123", "pk_test_123", "whsec_123"))
    Stripe::Client.new(config: config)
  end

  test "raises a configuration error with no secret key instead of ever hitting the network" do
    error = assert_raises(Stripe::Client::ConfigurationError) do
      client(config: FakeConfig.new(nil, nil, nil)).create_step_checkout_session(
        customer_email: "a@example.com", success_url: "https://x", cancel_url: "https://x",
        product_name: "Fix", amount_cents: 1_000, currency: "usd"
      )
    end

    assert_match(/not configured/, error.message)
  end

  test "creates a combined build+subscription Checkout Session with both line items form-encoded" do
    with_http(json_response(200, { "id" => "cs_test_1", "url" => "https://checkout.stripe.com/cs_test_1" })) do |http|
      result = client.create_build_checkout_session(
        customer_email: "founder@example.com", success_url: "https://app/success", cancel_url: "https://app/cancel",
        product_name: "Deliverabl build", product_amount_cents: 300_00,
        subscription_name: "Deliverabl platform access", subscription_amount_cents: 30_00,
        interval: "month", currency: "usd", metadata: { project_id: "42" }
      )

      assert_equal "cs_test_1", result["id"]
      assert_equal "https://checkout.stripe.com/cs_test_1", result["url"]

      req = http.requests.sole
      assert_equal "https://api.stripe.com/v1/checkout/sessions", req.uri.to_s
      assert_equal "Bearer sk_test_123", req["Authorization"]
      body = Hash[URI.decode_www_form(req.body)]
      assert_equal "subscription", body["mode"]
      assert_equal "30000", body["line_items[0][price_data][unit_amount]"]
      assert_equal "3000", body["line_items[1][price_data][unit_amount]"]
      assert_equal "month", body["line_items[1][price_data][recurring][interval]"]
      assert_equal "42", body["metadata[project_id]"]
    end
  end

  test "creates a one-time Checkout Session for an approved Step" do
    with_http(json_response(200, { "id" => "cs_test_step", "url" => "https://checkout.stripe.com/cs_test_step" })) do |http|
      client.create_step_checkout_session(
        customer_email: "founder@example.com", success_url: "https://app/success", cancel_url: "https://app/cancel",
        product_name: "Fix: broken login button", amount_cents: 10_00, currency: "usd"
      )

      body = Hash[URI.decode_www_form(http.requests.sole.body)]
      assert_equal "payment", body["mode"]
      assert_equal "1000", body["line_items[0][price_data][unit_amount]"]
      assert_nil body["line_items[0][price_data][recurring][interval]"]
    end
  end

  test "cancel_subscription_at_period_end sends cancel_at_period_end=true" do
    with_http(json_response(200, { "id" => "sub_1", "cancel_at_period_end" => true })) do |http|
      result = client.cancel_subscription_at_period_end("sub_1")

      assert result["cancel_at_period_end"]
      body = Hash[URI.decode_www_form(http.requests.sole.body)]
      assert_equal "true", body["cancel_at_period_end"]
    end
  end

  test "raises when Stripe rejects the API key" do
    with_http(json_response(401, { "error" => { "message" => "Invalid API Key provided" } })) do
      error = assert_raises(Stripe::Client::Error) { client.retrieve_subscription("sub_1") }
      assert_match(/rejected our API key/, error.message)
    end
  end

  test "construct_event verifies the signature and returns the parsed payload" do
    payload = JSON.generate({ "id" => "evt_1", "type" => "checkout.session.completed" })
    timestamp = Time.current.to_i
    signature = OpenSSL::HMAC.hexdigest("SHA256", "whsec_123", "#{timestamp}.#{payload}")

    event = client.construct_event(payload: payload, signature_header: "t=#{timestamp},v1=#{signature}")

    assert_equal "evt_1", event["id"]
    assert_equal "checkout.session.completed", event["type"]
  end

  test "construct_event raises when the signature does not match" do
    payload = JSON.generate({ "id" => "evt_1" })
    timestamp = Time.current.to_i

    assert_raises(Stripe::Client::SignatureVerificationError) do
      client.construct_event(payload: payload, signature_header: "t=#{timestamp},v1=deadbeef")
    end
  end

  test "construct_event raises a configuration error with no webhook secret configured" do
    assert_raises(Stripe::Client::ConfigurationError) do
      client(config: FakeConfig.new("sk_test_123", "pk_test_123", nil)).construct_event(payload: "{}", signature_header: "t=1,v1=x")
    end
  end
end
