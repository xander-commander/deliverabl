module Ai
  class Generation
    private

    def with_quota(feature)
      generation = Quota.reserve!(project: project, user: user, feature: feature)
      data, provider_response_id = yield
      generation.update!(status: :succeeded, provider_response_id: provider_response_id)
      data
    rescue Error => error
      generation&.update!(status: :failed, error_code: error.class.name.demodulize.underscore)
      raise
    end

    def normalized_name(value, maximum:)
      name = value.to_s.squish
      raise InvalidResponseError, "OpenAI returned an incomplete proposal. Please try again." if name.blank? || name.length > maximum

      name
    end
  end
end
