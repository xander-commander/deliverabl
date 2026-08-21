require "test_helper"

class RailwayConnectionsControllerTest < ActionDispatch::IntegrationTest
  test "requires authentication" do
    post railway_connection_path

    assert_redirected_to new_user_session_path
  end

  test "redirects to Railway's authorization url and stashes the CSRF state" do
    sign_in users(:one)
    config = Rails.application.config.x.railway_oauth
    original = [ config.client_id, config.client_secret, config.redirect_uri ]
    config.client_id, config.client_secret, config.redirect_uri = "client-1", "secret-1", "https://deliverabl.io/railway/callback"

    post railway_connection_path

    assert_response :redirect
    assert_match %r{\Ahttps://backboard\.railway\.com/oauth/auth\?}, response.location
    assert session[:railway_oauth_connection]["state"].present?
  ensure
    config.client_id, config.client_secret, config.redirect_uri = original
  end

  test "revoking a connection clears its tokens and removes it from the active list" do
    sign_in users(:one)
    connection = users(:one).railway_connections.create!(external_account_id: "acct_1", access_token: "secret")

    delete railway_connection_path, params: { railway_connection_id: connection.id }

    assert_redirected_to edit_user_registration_path(anchor: "railway-connection")
    assert_not connection.reload.active?
    assert_nil connection.access_token
  end

  test "cannot revoke another user's connection" do
    sign_in users(:one)
    connection = users(:two).railway_connections.create!(external_account_id: "acct_2", access_token: "secret")

    delete railway_connection_path, params: { railway_connection_id: connection.id }

    assert_response :not_found
  end
end
