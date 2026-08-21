require "test_helper"

class Coding::ClaudeClientTest < ActiveSupport::TestCase
  FakeHttp = Struct.new(:responses, :bodies) do
    def request(request)
      self.bodies ||= []
      bodies << JSON.parse(request.body)
      responses.shift
    end
  end

  def json_response(body_hash)
    response = Net::HTTPOK.new("1.1", "200", "OK")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, JSON.generate(body_hash))
    response
  end

  def stub_http(http)
    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **, &block| block.call(http) }
    yield
  ensure
    Net::HTTP.define_singleton_method(:start, original_start)
  end

  test "returns the final text once the model stops without requesting a tool" do
    response = json_response(
      id: "msg_1", model: "claude-sonnet-5",
      stop_reason: "end_turn",
      usage: { input_tokens: 10, output_tokens: 5 },
      content: [ { type: "text", text: "All done." } ]
    )
    http = FakeHttp.new([ response ])

    result = stub_http(http) do
      Coding::ClaudeClient.new(api_key: "secret").run(system: "sys", prompt: "do it", tools: [], tool_executor: ->(_n, _i) { "" })
    end

    assert_equal "All done.", result.final_text
    assert_equal "end_turn", result.stop_reason
    assert_equal 10, result.usage["input_tokens"]
  end

  test "executes a requested tool and continues the conversation with its result" do
    tool_use_response = json_response(
      id: "msg_1", model: "claude-sonnet-5",
      stop_reason: "tool_use",
      usage: { input_tokens: 10, output_tokens: 5 },
      content: [ { type: "tool_use", id: "call_1", name: "read_file", input: { "path" => "app.rb" } } ]
    )
    final_response = json_response(
      id: "msg_2", model: "claude-sonnet-5",
      stop_reason: "end_turn",
      usage: { input_tokens: 12, output_tokens: 6 },
      content: [ { type: "text", text: "Finished after reading the file." } ]
    )
    http = FakeHttp.new([ tool_use_response, final_response ])
    executed = []
    tool_executor = ->(name, input) { executed << [ name, input ]; "file contents" }

    result = stub_http(http) do
      Coding::ClaudeClient.new(api_key: "secret").run(system: "sys", prompt: "do it", tools: [], tool_executor: tool_executor)
    end

    assert_equal [ [ "read_file", { "path" => "app.rb" } ] ], executed
    assert_equal "Finished after reading the file.", result.final_text
    assert_equal 22, result.usage["input_tokens"]
    second_request_messages = http.bodies.second.fetch("messages")
    tool_result_message = second_request_messages.last
    assert_equal "user", tool_result_message["role"]
    assert_equal "file contents", tool_result_message["content"].first["content"]
  end

  test "raises PerformanceError when tool iterations never converge" do
    looping_response = json_response(
      id: "msg_1", model: "claude-sonnet-5",
      stop_reason: "tool_use",
      usage: { input_tokens: 1, output_tokens: 1 },
      content: [ { type: "tool_use", id: "call_1", name: "run_command", input: { "command" => "echo hi" } } ]
    )
    http = FakeHttp.new(Array.new(Coding::ClaudeClient::MAX_TOOL_ITERATIONS) { looping_response })

    assert_raises(Coding::PerformanceError) do
      stub_http(http) do
        Coding::ClaudeClient.new(api_key: "secret").run(system: "sys", prompt: "loop forever", tools: [], tool_executor: ->(_n, _i) { "ok" })
      end
    end
  end

  test "a failing tool call reports the error back to the model instead of raising" do
    tool_use_response = json_response(
      id: "msg_1", model: "claude-sonnet-5",
      stop_reason: "tool_use",
      usage: { input_tokens: 1, output_tokens: 1 },
      content: [ { type: "tool_use", id: "call_1", name: "run_command", input: { "command" => "false" } } ]
    )
    final_response = json_response(
      id: "msg_2", model: "claude-sonnet-5", stop_reason: "end_turn",
      usage: { input_tokens: 1, output_tokens: 1 }, content: [ { type: "text", text: "Handled the failure." } ]
    )
    http = FakeHttp.new([ tool_use_response, final_response ])
    failing_executor = ->(_name, _input) { raise "boom" }

    result = stub_http(http) do
      Coding::ClaudeClient.new(api_key: "secret").run(system: "sys", prompt: "try it", tools: [], tool_executor: failing_executor)
    end

    assert_equal "Handled the failure.", result.final_text
    tool_result = http.bodies.second.fetch("messages").last["content"].first
    assert_equal "Error: boom", tool_result["content"]
  end

  test "raises Coding::ProviderError for a rejected request" do
    response = Net::HTTPBadRequest.new("1.1", "400", "Bad Request")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, JSON.generate(error: { message: "invalid api key" }))
    http = FakeHttp.new([ response ])

    error = assert_raises(Coding::ProviderError) do
      stub_http(http) do
        Coding::ClaudeClient.new(api_key: "secret").run(system: "sys", prompt: "do it", tools: [], tool_executor: ->(_n, _i) { "" })
      end
    end

    assert_includes error.message, "invalid api key"
  end

  test "raises Coding::ConfigurationError when no API key is available" do
    original = Rails.application.config.x.coding.anthropic_api_key
    Rails.application.config.x.coding.anthropic_api_key = nil

    assert_raises(Coding::ConfigurationError) { Coding::ClaudeClient.new }
  ensure
    Rails.application.config.x.coding.anthropic_api_key = original
  end
end
