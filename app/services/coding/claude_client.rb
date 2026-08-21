require "net/http"
require "json"
require "timeout"

module Coding
  # Anthropic Messages API client with tool use, raw HTTP (no SDK dependency),
  # matching the house style of Ai::Client. Runs inside Deliverabl's own job
  # process — only an outbound HTTPS call, so the Anthropic API key never needs to
  # leave Deliverabl's side. Tool *execution* is delegated to whatever `tool_executor`
  # the caller supplies (in production, a Coding::Workspace backed by an isolated
  # Coding::Environment) — this client only drives the conversation loop.
  class ClaudeClient
    ENDPOINT = URI("https://api.anthropic.com/v1/messages")
    API_VERSION = "2023-06-01"
    MAX_TOOL_ITERATIONS = 40

    Result = Data.define(:transcript, :final_text, :stop_reason, :usage, :model, :request_id, :elapsed_ms) do
      def initialize(transcript:, final_text:, stop_reason:, usage: {}, model: nil, request_id: nil, elapsed_ms: nil)
        super
      end
    end

    def initialize(
      api_key: Rails.application.config.x.coding.anthropic_api_key.presence || (raise ConfigurationError, "Coding agent is not configured yet."),
      model: Rails.application.config.x.coding.anthropic_model,
      max_output_tokens: 8_000,
      request_timeout: 180
    )
      @api_key = api_key
      @model = model
      @max_output_tokens = max_output_tokens
      @request_timeout = request_timeout
    end

    # tools: array of {name:, description:, input_schema:} (Anthropic tool-use format)
    # tool_executor: responds to #call(name, input_hash) -> String, raising on failure
    def run(system:, prompt:, tools:, tool_executor:)
      started_at = monotonic
      messages = [ { role: "user", content: prompt } ]
      transcript = [ { type: "prompt", text: prompt } ]
      usage = { "input_tokens" => 0, "output_tokens" => 0 }

      MAX_TOOL_ITERATIONS.times do
        response = perform_request(system: system, messages: messages, tools: tools)
        accumulate_usage!(usage, response["usage"])
        content_blocks = response.fetch("content", [])
        transcript << { type: "message", role: "assistant", content: content_blocks }
        messages << { role: "assistant", content: content_blocks }

        if response["stop_reason"] == "tool_use"
          messages << { role: "user", content: run_tools(content_blocks, tool_executor, transcript) }
          next
        end

        return build_result(transcript, content_blocks, response, usage, started_at)
      end

      raise PerformanceError, "Coding agent exceeded #{MAX_TOOL_ITERATIONS} tool-use iterations without finishing."
    end

    private

    def run_tools(content_blocks, tool_executor, transcript)
      content_blocks.select { |block| block["type"] == "tool_use" }.map do |block|
        result_text = begin
          tool_executor.call(block["name"], block["input"]).to_s
        rescue StandardError => error
          "Error: #{error.message}"
        end
        transcript << { type: "tool_call", name: block["name"], input: block["input"], result: result_text }
        { type: "tool_result", tool_use_id: block["id"], content: result_text }
      end
    end

    def build_result(transcript, content_blocks, response, usage, started_at)
      final_text = content_blocks.select { |block| block["type"] == "text" }.map { |block| block["text"] }.join
      Result.new(
        transcript: transcript,
        final_text: final_text,
        stop_reason: response["stop_reason"],
        usage: usage,
        model: response["model"],
        request_id: response["id"],
        elapsed_ms: elapsed_ms_since(started_at)
      )
    end

    def accumulate_usage!(usage, response_usage)
      return unless response_usage

      usage["input_tokens"] += response_usage["input_tokens"].to_i
      usage["output_tokens"] += response_usage["output_tokens"].to_i
    end

    def perform_request(system:, messages:, tools:)
      request = Net::HTTP::Post.new(ENDPOINT)
      request["x-api-key"] = @api_key
      request["anthropic-version"] = API_VERSION
      request["content-type"] = "application/json"
      request.body = JSON.generate(model: @model, max_tokens: @max_output_tokens, system: system, messages: messages, tools: tools)

      response = Timeout.timeout(@request_timeout) do
        Net::HTTP.start(ENDPOINT.host, ENDPOINT.port, use_ssl: true, open_timeout: 10, read_timeout: @request_timeout) { |http| http.request(request) }
      end
      raise ProviderError, provider_error_message(response) unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body)
    rescue JSON::ParserError
      raise InvalidResponseError, "The coding agent returned an invalid response."
    rescue Timeout::Error, Net::OpenTimeout, Net::ReadTimeout
      raise PerformanceError, "The coding agent timed out. Please retry."
    rescue SocketError, SystemCallError
      raise ProviderError, "The coding agent service could not be reached. Please retry."
    end

    def provider_error_message(response)
      message = JSON.parse(response.body).dig("error", "message").to_s.squish.first(500)
      message.presence || "The coding agent request was rejected."
    rescue JSON::ParserError
      "The coding agent request was rejected."
    end

    def monotonic
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def elapsed_ms_since(started_at)
      ((monotonic - started_at) * 1_000).round
    end
  end
end
