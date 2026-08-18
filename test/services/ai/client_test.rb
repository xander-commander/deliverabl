require "test_helper"

class Ai::ClientTest < ActiveSupport::TestCase
  test "roadmap client uses the configured factory when it is available" do
    expected = Object.new
    original = Rails.application.config.x.ai.roadmap_client_factory
    Rails.application.config.x.ai.roadmap_client_factory = -> { expected }

    assert_same expected, Ai::Client.for_roadmap
  ensure
    Rails.application.config.x.ai.roadmap_client_factory = original
  end

  test "roadmap client safely falls back when a running process has not loaded its factory" do
    config = Rails.application.config.x.ai
    original_factory = config.roadmap_client_factory
    original_model = config.roadmap_model
    original_effort = config.roadmap_reasoning_effort
    config.roadmap_client_factory = nil
    config.roadmap_model = nil
    config.roadmap_reasoning_effort = nil
    original_api_key = ENV["OPENAI_API_KEY"]
    ENV["OPENAI_API_KEY"] = "test-key"

    client = Ai::Client.for_roadmap
    assert_equal "gpt-5.6-terra", client.model
    assert_equal "medium", client.send(:reasoning_effort_for)
  ensure
    original_api_key.nil? ? ENV.delete("OPENAI_API_KEY") : ENV["OPENAI_API_KEY"] = original_api_key
    config.roadmap_client_factory = original_factory
    config.roadmap_model = original_model
    config.roadmap_reasoning_effort = original_effort
  end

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
      usage: { input_tokens: 100, output_tokens: 50, output_tokens_details: { reasoning_tokens: 20 }, total_tokens: 150 },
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
    assert_equal({ "effort" => "low" }, http.request_body.fetch("reasoning"))
    assert_equal 1, events.size
    assert_equal true, events.first.fetch(:success)
    assert_equal 100, events.first.fetch(:input_tokens)
    assert_equal 50, events.first.fetch(:output_tokens)
    assert_equal 20, events.first.fetch(:reasoning_tokens)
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
            feature: :project_plan
          )
        end
      end
    ensure
      Net::HTTP.define_singleton_method(:start, original_start)
    end

    assert_instance_of Ai::PerformanceError, error
    assert_equal "AI generation timed out. Please try again.", error.message
    assert_equal false, events.sole.fetch(:success)
    assert_equal "performance_timeout", events.sole.fetch(:failure_reason)
    assert_operator events.sole.fetch(:elapsed_ms), :<, 1_000
  end

  test "reports an incomplete response and instruments the provider reason" do
    response = Net::HTTPOK.new("1.1", "200", "OK")
    response["x-request-id"] = "req_incomplete"
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, JSON.generate(
      id: "resp_incomplete",
      status: "incomplete",
      incomplete_details: { reason: "max_output_tokens" },
      model: "gpt-5.6-sol",
      usage: { input_tokens: 1_038, output_tokens: 3_000, total_tokens: 4_038 },
      output: [ { type: "reasoning" } ]
    ))
    http = FakeHttp.new(response)
    events = []
    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **, &block| block.call(http) }

    error = assert_raises(Ai::ProviderError) do
      ActiveSupport::Notifications.subscribed(->(event) { events << event.payload }, "request.ai") do
        Ai::Client.new(api_key: "secret", model: "gpt-5.6").generate(
          instructions: "instructions", input: "requirements", schema_name: "schema",
          schema: { type: "object" }, feature: :requirements_generation, max_output_tokens: 3_000
        )
      end
    end

    assert_equal "Generation reached its output limit before finishing. Please retry.", error.message
    assert_equal "resp_incomplete", events.sole.fetch(:response_id)
    assert_equal "incomplete", events.sole.fetch(:response_status)
    assert_equal "max_output_tokens", events.sole.fetch(:incomplete_reason)
    assert_equal 3_000, events.sole.fetch(:output_tokens)
  ensure
    Net::HTTP.define_singleton_method(:start, original_start) if original_start
  end

  test "surfaces the provider message for a rejected request" do
    response = Net::HTTPBadRequest.new("1.1", "400", "Bad Request")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, JSON.generate(error: { message: "Unsupported parameter: temperature" }))
    http = FakeHttp.new(response)
    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **, &block| block.call(http) }

    error = assert_raises(Ai::ProviderError) do
      Ai::Client.new(api_key: "secret", model: "gpt-5.6").generate(
        instructions: "instructions", input: "requirements", schema_name: "schema",
        schema: { type: "object" }, feature: :requirements_generation
      )
    end

    assert_equal "The generation request was rejected: Unsupported parameter: temperature", error.message
  ensure
    Net::HTTP.define_singleton_method(:start, original_start) if original_start
  end

  test "falls back to the centralized reasoning effort" do
    client = Ai::Client.new(api_key: "secret", model: "gpt-5.6")

    assert_equal "low", client.send(:reasoning_effort_for)
  end

  test "rejects reasoning above the production maximum" do
    client = Ai::Client.new(api_key: "secret", model: "gpt-5.6-sol", reasoning_effort: "high")

    error = assert_raises(Ai::ConfigurationError) do
      client.send(:reasoning_effort_for)
    end

    assert_equal "AI reasoning effort must be low or medium.", error.message
  end

  test "does not impose a production request deadline" do
    client = Ai::Client.new(api_key: "secret", model: "gpt-5-mini")

    assert_nil client.instance_variable_get(:@request_timeout)
  end

  test "does not send reasoning parameters to the production GPT-4.1 model" do
    response = Net::HTTPOK.new("1.1", "200", "OK")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, JSON.generate(
      id: "resp_legacy_reload",
      model: "gpt-4.1-2025-04-14",
      output: [ { type: "message", content: [ { type: "output_text", text: '{"ok":true}' } ] } ]
    ))
    http = FakeHttp.new(response)
    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **, &block| block.call(http) }

    Ai::Client.new(api_key: "secret", model: "gpt-4.1").generate(
      instructions: "instructions", input: "input", schema_name: "schema",
      schema: { type: "object" }, feature: :requirements_generation
    )

    assert_nil http.request_body["reasoning"]
  ensure
    Net::HTTP.define_singleton_method(:start, original_start) if original_start
  end
end
