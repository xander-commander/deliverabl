class RailwayCallbacksController < ApplicationController
  before_action :authenticate_user!

  def show
    connection_session = session.delete(:railway_oauth_connection)
    validate_connection!(connection_session)
    return redirect_to(profile_railway_path, alert: "Railway connection was canceled. You can try again.") if params[:error].present? || params[:code].blank?

    token_response = railway_client.exchange_code(params[:code])
    persist_connection(token_response)
    redirect_to profile_railway_path, notice: "Railway connected."
  rescue Railway::Client::Error, KeyError => error
    Rails.logger.info("Railway connection failed user_id=#{current_user.id} error=#{error.class.name}")
    redirect_to profile_railway_path, alert: error.is_a?(Railway::Client::Error) ? error.message : "Railway did not complete the connection. Please try again."
  end

  private

  def validate_connection!(connection_session)
    valid = connection_session.is_a?(Hash) && connection_session["state"].present? && params[:state].present? &&
      connection_session["created_at"].to_i > 15.minutes.ago.to_i &&
      ActiveSupport::SecurityUtils.secure_compare(connection_session["state"], params[:state].to_s)
    raise Railway::Client::Unauthorized, "The Railway connection expired or could not be verified. Please try again." unless valid
  end

  def persist_connection(token_response)
    account_id = decode_account_id(token_response.fetch("id_token"))
    connection = current_user.railway_connections.find_or_initialize_by(external_account_id: account_id)
    connection.assign_attributes(
      access_token: token_response.fetch("access_token"),
      refresh_token: token_response["refresh_token"],
      access_token_expires_at: expires_at(token_response["expires_in"]),
      scope: token_response["scope"],
      revoked_at: nil
    )
    connection.save!
    connection
  end

  # The id_token is a JWT; we only need its subject claim to identify the Railway
  # account, not to verify the token itself (the access_token is what's actually
  # used against Railway's API, and it was already obtained over a direct,
  # server-to-server TLS connection to Railway's own token endpoint).
  def decode_account_id(id_token)
    payload_segment = id_token.split(".")[1]
    raise Railway::Client::Error, "Railway returned an unexpected identity token." if payload_segment.blank?

    payload = JSON.parse(Base64.urlsafe_decode64(payload_segment.ljust((payload_segment.length + 3) & ~3, "=")))
    payload.fetch("sub")
  rescue JSON::ParserError, ArgumentError, KeyError
    raise Railway::Client::Error, "Railway returned an unexpected identity token."
  end

  def expires_at(seconds)
    seconds.present? ? Time.current + seconds.to_i.seconds : nil
  end

  def profile_railway_path
    edit_user_registration_path(anchor: "railway-connection")
  end

  def railway_client
    @railway_client ||= Railway::Client.new
  end
end
