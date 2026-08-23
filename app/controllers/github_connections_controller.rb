class GithubConnectionsController < ApplicationController
  before_action :authenticate_user!

  def create
    state = SecureRandom.urlsafe_base64(32)
    session[:github_app_connection] = {
      "state" => state,
      "created_at" => Time.current.to_i
    }
    redirect_to github_client.authorization_url(state: state), allow_other_host: true
  rescue Github::Client::Error => error
    redirect_to edit_user_registration_path(anchor: "github-connection"), alert: error.message
  end

  def destroy
    installation = GithubInstallation.find_signed!(params[:github_installation_id], purpose: :github_setup)
    raise ActiveRecord::RecordNotFound unless installation.user_id == current_user.id

    access_token = installation.user_access_token
    # A stale or already-invalid token means the remote revoke call itself fails —
    # that's not a reason to leave the customer stuck with a broken connection
    # they can't remove. Disconnect locally either way; GitHub's own record of
    # the authorization can be cleaned up on their end if the remote call failed.
    begin
      github_client.revoke_authorization(access_token) if access_token.present?
    rescue Github::Client::Error => error
      Rails.logger.warn(event: "github_connection.revoke_failed", user_id: current_user.id, error_class: error.class.name)
    end
    installations_for_token(access_token, fallback: installation).each(&:mark_revoked!)
    redirect_to edit_user_registration_path(anchor: "github-connection"), notice: "GitHub unlinked from Deliverabl. Your repositories and code remain in GitHub."
  end

  private

  def github_client
    @github_client ||= Github::Client.new
  end

  def installations_for_token(access_token, fallback:)
    return [ fallback ] if access_token.blank?

    current_user.github_installations.where(revoked_at: nil).select do |installation|
      candidate = installation.user_access_token
      candidate.present? && ActiveSupport::SecurityUtils.secure_compare(candidate, access_token)
    end
  end
end
