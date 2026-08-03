# frozen_string_literal: true

module Users
  class RegistrationsController < Devise::RegistrationsController
    SIGNUP_RATE_LIMIT_STORE = if Rails.env.test?
      ActiveSupport::Cache::MemoryStore.new
    else
      Rails.cache
    end

    rate_limit to: 10,
      within: 1.hour,
      store: SIGNUP_RATE_LIMIT_STORE,
      only: :create

    before_action :reject_honeypot, only: :create

    private

    def reject_honeypot
      head :unprocessable_content if params[:company_website].present?
    end
  end
end
