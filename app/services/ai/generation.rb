module Ai
  class Generation
    private

    def with_quota(feature, document_bytes: nil, extracted_text_characters: nil, source_note_ids: [], source_document_ids: [], generation: nil, provider: "openai")
      generation ||= Quota.reserve!(
        project: project,
        user: user,
        feature: feature,
        source_note_ids: source_note_ids,
        source_document_ids: source_document_ids
      )
      data, result = yield
      usage = result.usage || {}
      input_tokens = usage["input_tokens"]
      output_tokens = usage["output_tokens"]
      cost_cents = Ai::Cost.calculate(model: result.model, input_tokens: input_tokens, output_tokens: output_tokens)
      generation.update!(
        status: :succeeded,
        provider_response_id: result.response_id,
        provider_request_id: result.request_id,
        model: result.model,
        openai_elapsed_ms: result.elapsed_ms,
        input_tokens: input_tokens,
        output_tokens: output_tokens,
        total_tokens: usage["total_tokens"] || (input_tokens.to_i + output_tokens.to_i),
        provider: provider,
        cost_cents: cost_cents,
        document_bytes: document_bytes,
        extracted_text_characters: extracted_text_characters,
        completed_at: Time.current,
        result_payload: generation.project_plan? || generation.milestone_implementation_prompt? ? data : generation.result_payload
      )
      project.autonomous_build&.record_spend!(cost_cents)
      data.is_a?(Hash) ? data.merge(generation_id: generation.id) : data
    rescue Error => error
      generation&.update!(status: :failed, error_code: error.class.name.demodulize.underscore, completed_at: Time.current)
      raise
    end

    def normalized_name(value, maximum:)
      name = value.to_s.squish
      raise InvalidResponseError, "Deliverabl returned an incomplete proposal. Please try again." if name.blank? || name.length > maximum

      name
    end
  end
end
