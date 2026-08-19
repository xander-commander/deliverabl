class GithubCallbacksController < ApplicationController
  before_action :authenticate_user!

  def show
    connection = session.delete(:github_app_connection)
    @project = validated_project(connection)
    return redirect_to(project_github_repository_path(@project), alert: "GitHub connection was canceled. You can try again.") if params[:error].present? || params[:installation_id].blank? || params[:code].blank?

    token_response = github_client.exchange_code(params[:code])
    user_token = token_response.fetch("access_token")
    installation_data = github_client.installation(params[:installation_id])
    github_client.verify_installation_for_user!(params[:installation_id], user_token)
    verify_permissions!(installation_data)
    installation = persist_installation(installation_data, token_response)
    @project.record_activity(current_user, "connected", "GitHub account", installation.account_login)
    redirect_to project_github_repository_path(@project, github_installation_id: installation.signed_id(purpose: :github_setup)), notice: "GitHub connected. Choose where this project’s private code should live."
  rescue Github::Client::Error, KeyError => error
    Rails.logger.info("GitHub connection failed user_id=#{current_user.id} error=#{error.class.name}")
    redirect_to fallback_path, alert: error.is_a?(Github::Client::Error) ? error.message : "GitHub did not complete the connection. Please try again."
  end

  private

  def validated_project(connection)
    valid = connection.is_a?(Hash) && connection["state"].present? && params[:state].present? &&
      connection["created_at"].to_i > 15.minutes.ago.to_i &&
      ActiveSupport::SecurityUtils.secure_compare(connection["state"], params[:state].to_s)
    raise Github::Client::PermissionDenied, "The GitHub connection expired or could not be verified. Please try again." unless valid

    current_user.projects.find(connection["project_id"])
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

  def verify_permissions!(data)
    permissions = data.fetch("permissions", {})
    return if permissions["administration"] == "write" && permissions["contents"] == "write"

    raise Github::Client::PermissionDenied, "Deliverabl needs repository administration and contents access. Update the GitHub App permissions, then reconnect."
  end

  def expires_at(seconds)
    seconds.present? ? Time.current + seconds.to_i.seconds : nil
  end

  def fallback_path
    @project ? project_github_repository_path(@project) : dashboard_path
  end

  def github_client
    @github_client ||= Github::Client.new
  end
end
