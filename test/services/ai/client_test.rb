require "test_helper"

class Ai::ClientTest < ActiveSupport::TestCase
  FakeHttp = Struct.new(:response, :request_body) do
    def request(request)
      self.request_body = JSON.parse(request.body)
      response
    end
  end

  SlowHttp = Struct.new(:delay) do
    def request(*)
      sleep delay
    end
  end

  test "sends a capped strict structured request and instruments safe usage metrics" do
    response = Net::HTTPOK.new("1.1", "200", "OK")
    response["x-request-id"] = "req_123"
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, JSON.generate(
      id: "resp_123",
      model: "gpt-5-mini-2025-08-07",
      usage: { input_tokens: 100, output_tokens: 50, total_tokens: 150 },
      output: [ { type: "message", content: [ { type: "output_text", text: '{"ok":true}' } ] } ]
    ))
    http = FakeHttp.new(response)
    events = []
    subscriber = ->(event) { events << event.payload }

    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **, &block| block.call(http) }
    begin
      ActiveSupport::Notifications.subscribed(subscriber, "request.ai") do
        result = Ai::Client.new(api_key: "secret", model: "gpt-5-mini").generate(
          instructions: "private instructions",
          input: "private requirements",
          schema_name: "test_schema",
          schema: { type: "object" },
          feature: :project_plan,
          max_output_tokens: 4_000,
          document_bytes: 321
        )

        assert_equal({ "ok" => true }, result.data)
        assert_equal "req_123", result.request_id
      end
    ensure
      Net::HTTP.define_singleton_method(:start, original_start)
    end

    assert_equal 4_000, http.request_body.fetch("max_output_tokens")
    assert_equal true, http.request_body.dig("text", "format", "strict")
    assert_nil http.request_body["reasoning"]
    assert_equal 1, events.size
    assert_equal true, events.first.fetch(:success)
    assert_equal 100, events.first.fetch(:input_tokens)
    assert_equal 50, events.first.fetch(:output_tokens)
    assert_equal 150, events.first.fetch(:total_tokens)
    assert_equal 321, events.first.fetch(:document_bytes)
    assert_nil events.first[:instructions]
    assert_nil events.first[:input]
  end

  test "enforces a total provider request deadline even when the connection stays active" do
    http = SlowHttp.new(1)
    events = []
    subscriber = ->(event) { events << event.payload }

    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **, &block| block.call(http) }
    begin
      error = assert_raises(Ai::ProviderError) do
        ActiveSupport::Notifications.subscribed(subscriber, "request.ai") do
          Ai::Client.new(api_key: "secret", model: "gpt-5-mini", request_timeout: 0.01).generate(
            instructions: "instructions",
            input: "requirements",
            schema_name: "test_schema",
            schema: { type: "object" },
            feature: :milestone_completeness_audit
          )
        end
      end
    ensure
      Net::HTTP.define_singleton_method(:start, original_start)
    end

    assert_equal "The generation service could not be reached. Please try again.", error.message
    assert_equal false, events.sole.fetch(:success)
    assert_operator events.sole.fetch(:elapsed_ms), :<, 1_000
  end
end
