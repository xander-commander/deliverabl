require "net/http"
require "json"

module Ai
  class Client
    ENDPOINT = URI("https://api.openai.com/v1/responses")
    Result = Data.define(:data, :response_id)

    def initialize(api_key: ENV.fetch("OPENAI_API_KEY") { raise ConfigurationError, "OpenAI is not configured yet." }, model: Rails.application.config.x.ai.model)
      @api_key = api_key
      @model = model
    end

    def generate(instructions:, input:, schema_name:, schema:)
      request = Net::HTTP::Post.new(ENDPOINT)
      request["Authorization"] = "Bearer #{@api_key}"
      request["Content-Type"] = "application/json"
      request.body = JSON.generate(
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
      )

      response = Net::HTTP.start(ENDPOINT.host, ENDPOINT.port, use_ssl: true, open_timeout: 10, read_timeout: 60) do |http|
        http.request(request)
      end
      raise ProviderError, provider_error_message(response) unless response.is_a?(Net::HTTPSuccess)

      payload = JSON.parse(response.body)
      text = extract_output_text(payload)
      raise InvalidResponseError, "OpenAI returned no structured plan." if text.blank?

      Result.new(data: JSON.parse(text), response_id: payload["id"])
    rescue JSON::ParserError
      raise InvalidResponseError, "OpenAI returned an invalid structured plan. Please try again."
    rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, SystemCallError
      raise ProviderError, "OpenAI could not be reached. Please try again."
    end

    private

    def extract_output_text(payload)
      payload.fetch("output", []).each do |output|
        next unless output["type"] == "message"

        output.fetch("content", []).each do |content|
          raise ProviderError, "OpenAI could not generate this proposal." if content["type"] == "refusal"
          return content["text"] if content["type"] == "output_text"
        end
      end
      nil
    end

    def provider_error_message(response)
      payload = JSON.parse(response.body)
      payload.dig("error", "message").presence || "OpenAI could not generate this proposal."
    rescue JSON::ParserError
      "OpenAI could not generate this proposal."
    end
  end
end
