require "net/http"
require "json"
require "timeout"

module Ai
  class Client
    ENDPOINT = URI("https://api.openai.com/v1/responses")
    REQUEST_TIMEOUT = 120
    Result = Data.define(:data, :response_id, :request_id, :model, :usage, :elapsed_ms) do
      def initialize(data:, response_id:, request_id: nil, model: nil, usage: {}, elapsed_ms: nil)
        super
      end
    end

    def initialize(api_key: ENV.fetch("OPENAI_API_KEY") { raise ConfigurationError, "Project generation is not configured yet." }, model: Rails.application.config.x.ai.model, request_timeout: REQUEST_TIMEOUT)
      @api_key = api_key
      @model = model
      @request_timeout = request_timeout
    end

    attr_reader :model

    def generate(instructions:, input:, schema_name:, schema:, feature:, max_output_tokens: nil, document_bytes: nil, extracted_text_characters: nil)
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      instrumentation = {
        feature: feature.to_s,
        model: model,
        document_bytes: document_bytes,
        extracted_text_characters: extracted_text_characters,
        success: false
      }
      request = Net::HTTP::Post.new(ENDPOINT)
      request["Authorization"] = "Bearer #{@api_key}"
      request["Content-Type"] = "application/json"
      payload = {
        model: @model,
        instructions: instructions,
        input: input,
        text: {
          format: {
            type: "json_schema",
            name: schema_name,
            strict: true,
            schema: schema
          }
        }
      }
      payload[:max_output_tokens] = max_output_tokens if max_output_tokens
      request.body = JSON.generate(payload)

      response = Timeout.timeout(@request_timeout) do
        Net::HTTP.start(ENDPOINT.host, ENDPOINT.port, use_ssl: true, open_timeout: 10, read_timeout: 120) do |http|
          http.request(request)
        end
      end
      instrumentation[:request_id] = response["x-request-id"]
      raise ProviderError, provider_error_message(response) unless response.is_a?(Net::HTTPSuccess)

      payload = JSON.parse(response.body)
      usage = payload.fetch("usage", {})
      instrumentation.merge!(
        model: payload["model"].presence || model,
        input_tokens: usage["input_tokens"],
        output_tokens: usage["output_tokens"],
        total_tokens: usage["total_tokens"]
      )
      text = extract_output_text(payload)
      raise InvalidResponseError, "Deliverabl returned no structured plan." if text.blank?
      data = JSON.parse(text)
      instrumentation[:success] = true

      Result.new(
        data: data,
        response_id: payload["id"],
        request_id: instrumentation[:request_id],
        model: instrumentation[:model],
        usage: usage,
        elapsed_ms: elapsed_ms_since(started_at)
      )
    rescue JSON::ParserError
      raise InvalidResponseError, "Deliverabl returned an invalid structured plan. Please try again."
    rescue Timeout::Error, Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError
      raise ProviderError, "The generation service could not be reached. Please try again."
    ensure
      instrumentation[:elapsed_ms] = elapsed_ms_since(started_at) if instrumentation
      ActiveSupport::Notifications.instrument("request.ai", instrumentation) if instrumentation
    end

    private

    def elapsed_ms_since(started_at)
      ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1_000).round
    end

    def extract_output_text(payload)
      payload.fetch("output", []).each do |output|
        next unless output["type"] == "message"

        output.fetch("content", []).each do |content|
          raise ProviderError, "Deliverabl could not generate this proposal." if content["type"] == "refusal"
          return content["text"] if content["type"] == "output_text"
        end
      end
      nil
    end

    def provider_error_message(response)
      JSON.parse(response.body)
      "Deliverabl could not generate this proposal."
    rescue JSON::ParserError
      "Deliverabl could not generate this proposal."
    end
  end
end
