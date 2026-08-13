require "test_helper"

class AuthenticationFlowTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    Users::RegistrationsController::SIGNUP_RATE_LIMIT_STORE.clear
  end

  test "user can log in and log out" do
    get new_user_session_url
    assert_response :success
    assert_select "h2", text: "Log in to deliverabl"
    assert_select "h1", text: /One clear place to see what comes next/
    assert_select "body", text: /personal or client projects/

    post user_session_url, params: {
      user: {
        email: users(:one).email,
        password: "password123456789"
      }
    }

    assert_redirected_to dashboard_url
    follow_redirect!
    assert_response :success

    delete destroy_user_session_url
    assert_redirected_to root_url
  end

  test "visitor can create an account" do
    get new_user_registration_url
    assert_response :success
    assert_select "h2", text: "Create your account"
    assert_select "h1", text: /Start the project.*Finish the project/m
    assert_select "body", text: /Manage your own SaaS ideas or client work/
    assert_select "body", text: /Made by an individual, for individuals/
    assert_select "body", text: /\$100/, count: 0
    assert_select "body", text: /before paying anything/i, count: 0
    assert_select "input[name='user[username]'][required]"
    assert_select "select[name='user[time_zone]'][required]"

    assert_emails 1 do
      assert_difference("User.count", 1) do
        post user_registration_url, params: {
          user: {
            full_name: "New User",
            username: "new_user",
            time_zone: "Mountain Time (US & Canada)",
            email: "new-user@example.com",
            password: "securepassword123",
            password_confirmation: "securepassword123",
            terms_accepted: "1"
          }
        }
      end
    end

    assert_redirected_to dashboard_url
    confirmation = ActionMailer::Base.deliveries.last
    assert_equal [ "new-user@example.com" ], confirmation.to
    assert_match(/Confirm/, confirmation.subject)
  end

  test "visitor can request password reset instructions" do
    assert_emails 1 do
      post user_password_url, params: { user: { email: users(:one).email } }
    end

    assert_redirected_to new_user_session_url
    reset = ActionMailer::Base.deliveries.last
    assert_equal [ users(:one).email ], reset.to
    assert_match(/Reset password/, reset.subject)
  end

  test "contact signup returns the new user to their requests" do
    get new_user_registration_url(return_to: requests_path)

    assert_difference("User.count", 1) do
      post user_registration_url, params: {
        user: {
          full_name: "Contact User",
          username: "contact_user",
          time_zone: "Pacific Time (US & Canada)",
          email: "contact-user@example.com",
          password: "securepassword123",
          password_confirmation: "securepassword123",
          terms_accepted: "1"
        }
      }
    end

    assert_redirected_to requests_url
  end

  test "signup reports when a username is unavailable" do
    assert_no_difference("User.count") do
      post user_registration_url, params: { user: { full_name: "Taken Name", username: "alex", time_zone: "Pacific Time (US & Canada)", email: "taken-name@example.com", password: "securepassword123", password_confirmation: "securepassword123", terms_accepted: "1" } }
    end

    assert_response :unprocessable_content
    assert_select "#error_explanation", text: /Username has already been taken/
  end

  test "account creation rejects a short password" do
    assert_no_difference("User.count") do
      post user_registration_url, params: {
        user: {
          full_name: "Short Password",
          email: "short-password@example.com",
          password: "seven77",
          password_confirmation: "seven77",
          terms_accepted: "1"
        }
      }
    end

    assert_response :unprocessable_content
    assert_select "#error_explanation"
  end

  test "honeypot rejects automated account creation" do
    assert_no_difference("User.count") do
      post user_registration_url, params: {
        company_website: "https://spam.example",
        user: {
          full_name: "Spam User",
          email: "spam@example.com",
          password: "securepassword123",
          password_confirmation: "securepassword123",
          terms_accepted: "1"
        }
      }
    end

    assert_response :unprocessable_content
  end

  test "repeated account creation is rate limited by IP" do
    10.times do
      post user_registration_url, params: {
        user: {
          full_name: "Repeated Signup",
          email: users(:one).email,
          password: "securepassword123",
          password_confirmation: "securepassword123",
          terms_accepted: "1"
        }
      }

      assert_response :unprocessable_content
    end

    post user_registration_url, params: {
      user: {
        full_name: "Repeated Signup",
        email: users(:one).email,
        password: "securepassword123",
        password_confirmation: "securepassword123",
        terms_accepted: "1"
      }
    }

    assert_response :too_many_requests
  end

  test "profile shows creator fields and requires typed deletion confirmation" do
    sign_in users(:one)
    get edit_user_registration_url

    assert_response :success
    assert_select "input[name='user[full_name]']"
    assert_select "input[name='user[username]']"
    assert_select "select[name='user[time_zone]']"
    assert_select "input[name='user[business_name]']"
    assert_select "input[name='user[website_url]']"
    assert_select "input[name='user[profile_private]']"

    assert_no_difference("User.count") do
      delete user_registration_url, params: { user: { delete_confirmation: "delete" } }
    end
    assert_redirected_to edit_user_registration_url
  end

  test "invited members can manage the same full profile" do
    sign_in users(:two)
    get edit_user_registration_url

    assert_response :success
    assert_select "input[name='user[email]']"
    assert_select "input[name='user[full_name]']"
  end
end
