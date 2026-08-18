require "net/http"
require "json"
require "timeout"

module Ai
  class Client
    ENDPOINT = URI("https://api.openai.com/v1/responses")
    DEFAULT_ROADMAP_MODEL = "gpt-5.6-terra"
    DEFAULT_ROADMAP_REASONING_EFFORT = "medium"
    PRODUCTION_REASONING_EFFORTS = %w[low medium].freeze
    Result = Data.define(:data, :response_id, :request_id, :model, :usage, :elapsed_ms) do
      def initialize(data:, response_id:, request_id: nil, model: nil, usage: {}, elapsed_ms: nil)
        super
      end
    end

    def initialize(api_key: ENV.fetch("OPENAI_API_KEY") { raise ConfigurationError, "Project generation is not configured yet." }, model: Rails.application.config.x.ai.model, reasoning_effort: nil, request_timeout: nil)
      @api_key = api_key
      @model = model
      @reasoning_effort = reasoning_effort
      @request_timeout = request_timeout
    end

    def self.for_roadmap
      factory = Rails.application.config.x.ai.roadmap_client_factory
      return factory.call if factory.respond_to?(:call)

      new(
        model: Rails.application.config.x.ai.roadmap_model.presence || ENV.fetch("OPENAI_ROADMAP_MODEL", DEFAULT_ROADMAP_MODEL),
        reasoning_effort: Rails.application.config.x.ai.roadmap_reasoning_effort.presence || ENV.fetch("OPENAI_ROADMAP_REASONING_EFFORT", DEFAULT_ROADMAP_REASONING_EFFORT)
      )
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
      reasoning_effort = reasoning_effort_for
      payload[:reasoning] = { effort: reasoning_effort } if reasoning_effort
      payload[:max_output_tokens] = max_output_tokens if max_output_tokens
      request.body = JSON.generate(payload)

      response = perform_request(request)
      instrumentation[:request_id] = response["x-request-id"]
      raise ProviderError, provider_error_message(response) unless response.is_a?(Net::HTTPSuccess)

      payload = JSON.parse(response.body)
      usage = payload.fetch("usage", {})
      instrumentation.merge!(
        response_id: payload["id"],
        response_status: payload["status"],
        incomplete_reason: payload.dig("incomplete_details", "reason"),
        model: payload["model"].presence || model,
        input_tokens: usage["input_tokens"],
        output_tokens: usage["output_tokens"],
        reasoning_tokens: usage.dig("output_tokens_details", "reasoning_tokens"),
        total_tokens: usage["total_tokens"]
      )
      raise ProviderError, incomplete_response_message(payload) if payload["status"] == "incomplete"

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
    rescue Timeout::Error, Net::OpenTimeout, Net::ReadTimeout
      instrumentation[:failure_reason] = "performance_timeout" if instrumentation
      raise PerformanceError, "AI generation timed out. Please try again."
    rescue SocketError, SystemCallError
      raise ProviderError, "The generation service could not be reached. Please try again."
    ensure
      instrumentation[:elapsed_ms] = elapsed_ms_since(started_at) if instrumentation
      ActiveSupport::Notifications.instrument("request.ai", instrumentation) if instrumentation
    end

    private

    def perform_request(request)
      request_call = lambda do
        Net::HTTP.start(ENDPOINT.host, ENDPOINT.port, use_ssl: true, open_timeout: 10, read_timeout: @request_timeout) do |http|
          http.request(request)
        end
      end

      return request_call.call unless @request_timeout

      Timeout.timeout(@request_timeout) { request_call.call }
    end

    def reasoning_effort_for
      return unless reasoning_model?
      effort = @reasoning_effort.presence || Rails.application.config.x.ai.reasoning_effort.presence || "low"
      unless effort.in?(PRODUCTION_REASONING_EFFORTS)
        raise ConfigurationError, "AI reasoning effort must be low or medium."
      end

      effort
    end

    def reasoning_model?
      model.to_s.start_with?("gpt-5")
    end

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
      message = JSON.parse(response.body).dig("error", "message").to_s.squish.first(500)
      return "Deliverabl could not generate this proposal." if message.blank?

      "The generation request was rejected: #{message}"
    rescue JSON::ParserError
      "Deliverabl could not generate this proposal."
    end

    def incomplete_response_message(payload)
      if payload.dig("incomplete_details", "reason") == "max_output_tokens"
        "Generation reached its output limit before finishing. Please retry."
      else
        "Generation stopped before it finished. Please retry."
      end
    end
  end
end
