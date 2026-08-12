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
    before_action :protect_demo_account, only: [ :edit, :update, :destroy ]

    def new
      session[:after_sign_up_path] = requests_path if params[:return_to] == requests_path
      super
    end

    def destroy
      unless params.dig(:user, :delete_confirmation) == "DELETE"
        redirect_to edit_user_registration_path, alert: "Type DELETE to confirm account deletion."
        return
      end

      super
    end

    protected

    def after_update_path_for(_resource)
      dashboard_path
    end

    def after_sign_up_path_for(_resource)
      session.delete(:after_sign_up_path) || dashboard_path
    end

    private

    def protect_demo_account
      return unless current_user&.demo_account?

      redirect_to dashboard_path, alert: "Profile changes are disabled in the demo."
    end

    def reject_honeypot
      head :unprocessable_content if params[:company_website].present?
    end
  end
end
