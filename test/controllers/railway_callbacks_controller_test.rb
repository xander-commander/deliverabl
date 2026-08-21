require "test_helper"

class RailwayCallbacksControllerTest < ActionDispatch::IntegrationTest
  FakeHttp = Struct.new(:response) { def request(_r) = response }

  def jwt_with_subject(subject)
    header = Base64.urlsafe_encode64(JSON.generate({ "alg" => "none" }), padding: false)
    payload = Base64.urlsafe_encode64(JSON.generate({ "sub" => subject }), padding: false)
    "#{header}.#{payload}.signature"
  end

  def stub_token_response(body)
    response = Net::HTTPOK.new("1.1", "200", "OK")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, JSON.generate(body))
    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **, &block| block.call(FakeHttp.new(response)) }
    yield
  ensure
    Net::HTTP.define_singleton_method(:start, original_start)
  end

  def stub_railway_config
    config = Rails.application.config.x.railway_oauth
    original = [ config.client_id, config.client_secret, config.redirect_uri ]
    config.client_id, config.client_secret, config.redirect_uri = "client-1", "secret-1", "https://deliverabl.io/railway/callback"
    yield
  ensure
    config.client_id, config.client_secret, config.redirect_uri = original
  end

  def start_connection(user)
    sign_in user
    post railway_connection_path
  end

  test "requires authentication" do
    get railway_oauth_callback_path

    assert_redirected_to new_user_session_path
  end

  test "rejects a callback whose state does not match the one that was stashed" do
    stub_railway_config { start_connection(users(:one)) }

    get railway_oauth_callback_path, params: { code: "abc", state: "wrong-state" }

    assert_redirected_to edit_user_registration_path(anchor: "railway-connection")
    assert_equal "The Railway connection expired or could not be verified. Please try again.", flash[:alert]
  end

  test "treats a canceled authorization (no code) as a cancellation, not an error" do
    stub_railway_config { start_connection(users(:one)) }
    state = session[:railway_oauth_connection]["state"]

    get railway_oauth_callback_path, params: { error: "access_denied", state: state }

    assert_redirected_to edit_user_registration_path(anchor: "railway-connection")
    assert_equal "Railway connection was canceled. You can try again.", flash[:alert]
  end

  test "exchanges the code and persists a new connection with its tokens" do
    stub_railway_config { start_connection(users(:one)) }
    state = session[:railway_oauth_connection]["state"]

    stub_railway_config do
      stub_token_response(
        "access_token" => "tok", "refresh_token" => "refresh", "expires_in" => 3600,
        "scope" => "openid offline_access", "id_token" => jwt_with_subject("railway-acct-1")
      ) do
        get railway_oauth_callback_path, params: { code: "auth-code", state: state }
      end
    end

    assert_redirected_to edit_user_registration_path(anchor: "railway-connection")
    connection = users(:one).railway_connections.find_by!(external_account_id: "railway-acct-1")
    assert_equal "tok", connection.access_token
    assert_equal "refresh", connection.refresh_token
    assert connection.active?
  end

  test "reconnecting the same Railway account updates the existing record instead of duplicating it" do
    users(:one).railway_connections.create!(external_account_id: "railway-acct-1", access_token: "old-token")
    stub_railway_config { start_connection(users(:one)) }
    state = session[:railway_oauth_connection]["state"]

    stub_railway_config do
      stub_token_response("access_token" => "new-token", "id_token" => jwt_with_subject("railway-acct-1")) do
        get railway_oauth_callback_path, params: { code: "auth-code", state: state }
      end
    end

    assert_equal 1, users(:one).railway_connections.where(external_account_id: "railway-acct-1").count
    assert_equal "new-token", users(:one).railway_connections.find_by!(external_account_id: "railway-acct-1").access_token
  end
end
