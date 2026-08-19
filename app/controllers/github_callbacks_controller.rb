class GithubCallbacksController < ApplicationController
  before_action :authenticate_user!

  def show
    connection = session.delete(:github_app_connection)
    validate_connection!(connection)
    return redirect_to(profile_github_path, alert: "GitHub connection was canceled. You can try again.") if params[:error].present? || params[:code].blank?

    token_response = github_client.exchange_code(params[:code])
    user_token = token_response.fetch("access_token")
    installation_data = available_installations(user_token)
    return begin_installation if installation_data.empty?

    installations = installation_data.map do |data|
      verify_permissions!(data)
      persist_installation(data, token_response)
    end
    redirect_to profile_github_path, notice: "GitHub connected as #{installations.map(&:account_login).to_sentence}."
  rescue Github::Client::Error, KeyError => error
    Rails.logger.info("GitHub connection failed user_id=#{current_user.id} error=#{error.class.name}")
    redirect_to fallback_path, alert: error.is_a?(Github::Client::Error) ? error.message : "GitHub did not complete the connection. Please try again."
  end

  private

  def validate_connection!(connection)
    valid = connection.is_a?(Hash) && connection["state"].present? && params[:state].present? &&
      connection["created_at"].to_i > 15.minutes.ago.to_i &&
      ActiveSupport::SecurityUtils.secure_compare(connection["state"], params[:state].to_s)
    raise Github::Client::PermissionDenied, "The GitHub connection expired or could not be verified. Please try again." unless valid
  end

  def persist_installation(data, token_response)
    installation = current_user.github_installations.find_or_initialize_by(account_id: data.dig("account", "id"))
    installation.assign_attributes(
      installation_id: data.fetch("id"),
      account_login: data.dig("account", "login"),
      account_type: data.dig("account", "type"),
      repository_selection: data.fetch("repository_selection"),
      permissions: data.fetch("permissions", {}),
      revoked_at: nil,
      user_access_token: token_response.fetch("access_token"),
      refresh_token: token_response["refresh_token"],
      user_access_token_expires_at: expires_at(token_response["expires_in"]),
      refresh_token_expires_at: expires_at(token_response["refresh_token_expires_in"])
    )
    installation.save!
    installation
  end

  def available_installations(user_token)
    if params[:installation_id].present?
      github_client.verify_installation_for_user!(params[:installation_id], user_token)
      [ github_client.installation(params[:installation_id]) ]
    else
      github_client.user_installations(user_token).reject { |installation| installation["suspended_at"].present? }
    end
  end

  def begin_installation
    state = SecureRandom.urlsafe_base64(32)
    session[:github_app_connection] = { "state" => state, "created_at" => Time.current.to_i }
    redirect_to github_client.installation_url(state: state), allow_other_host: true
  end

  def verify_permissions!(data)
    permissions = data.fetch("permissions", {})
    return if permissions["administration"] == "write" && permissions["contents"] == "write"

    raise Github::Client::PermissionDenied, "Deliverabl needs repository administration and contents access. Update the GitHub App permissions, then reconnect."
  end

  def expires_at(seconds)
    seconds.present? ? Time.current + seconds.to_i.seconds : nil
  end

  def fallback_path
    profile_github_path
  end

  def profile_github_path
    edit_user_registration_path(anchor: "github-connection")
  end

  def github_client
    @github_client ||= Github::Client.new
  end
end
