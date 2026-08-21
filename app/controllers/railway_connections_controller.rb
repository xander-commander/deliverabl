class RailwayConnectionsController < ApplicationController
  before_action :authenticate_user!

  def create
    state = SecureRandom.urlsafe_base64(32)
    session[:railway_oauth_connection] = {
      "state" => state,
      "created_at" => Time.current.to_i
    }
    redirect_to railway_client.authorization_url(state: state), allow_other_host: true
  rescue Railway::Client::Error => error
    redirect_to edit_user_registration_path(anchor: "railway-connection"), alert: error.message
  end

  def destroy
    connection = current_user.railway_connections.find(params[:railway_connection_id])
    connection.mark_revoked!
    redirect_to edit_user_registration_path(anchor: "railway-connection"), notice: "Railway unlinked from Deliverabl. Your project and hosting remain on Railway."
  end

  private

  def railway_client
    @railway_client ||= Railway::Client.new
  end
end
