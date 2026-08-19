require "test_helper"

class PrivacyModeTest < ActionDispatch::IntegrationTest
  test "landing page is unbranded and links to login" do
    with_privacy_mode do
      get root_url

      assert_response :success
      assert_select "title", text: "Login"
      assert_select "main", text: /\ALogin\z/
      assert_select "a[href='#{new_user_session_path}']", text: "Login"
      assert_no_match(/deliverabl/i, response.body)
      assert_select "nav, footer", count: 0
      assert_select "meta[name='description']", count: 0
    end
  end

  test "login stays minimal and functional for an existing user" do
    with_privacy_mode do
      get new_user_session_url

      assert_response :success
      assert_select "form[action='#{user_session_path}']"
      assert_select "input[name='user[email]']"
      assert_select "input[name='user[password]']"
      assert_select "title", text: "Login"
      assert_no_match(/deliverabl/i, response.body)
      assert_select "nav, footer", count: 0
      assert_select "a[href='#{new_user_registration_path}']", count: 0
      assert_select "meta[name='description']", count: 0

      post user_session_url, params: {
        user: { email: users(:one).email, password: "password123456789" }
      }

      assert_redirected_to dashboard_url
      follow_redirect!
      assert_response :success
    end
  end

  test "signed-in dashboard and project tracker stay unbranded" do
    with_privacy_mode do
      sign_in users(:one)

      get dashboard_url
      assert_response :success
      assert_select "title", text: "Dashboard"
      assert_select ".wordmark", count: 0
      assert_select "link[rel='icon'], link[rel='apple-touch-icon']", count: 0
      assert_no_match(/\bdeliverabl\b/i, response.body)

      project = projects(:public_website)
      get client_project_url(project.share_token)
      assert_response :success
      assert_select "title", text: "#{project.name} status"
      assert_select ".wordmark", count: 0
      assert_no_match(/\bdeliverabl\b/i, response.body)
    end
  end

  test "admin dashboard stays unbranded" do
    with_privacy_mode do
      sign_in users(:admin)

      get admin_root_url
      assert_response :success
      assert_select "title", text: "Admin"
      assert_select ".wordmark", count: 0
      assert_select "main > p", text: "Admin"
      assert_no_match(/\bdeliverabl\b/i, response.body)
    end
  end

  test "signup hire and privacy are completely blank" do
    with_privacy_mode do
      [ new_user_registration_url, hire_url, privacy_url, terms_url ].each do |url|
        get url

        assert_response :success
        assert_empty response.body
      end

      assert_no_difference("User.count") do
        post user_registration_url, params: {
          user: {
            full_name: "Hidden Signup",
            username: "hidden_signup",
            email: "hidden@example.test",
            password: "password123456789",
            password_confirmation: "password123456789",
            terms_accepted: "1"
          }
        }
      end
      assert_response :success
      assert_empty response.body
    end
  end

  test "turning privacy mode off restores the existing public pages" do
    without_privacy_mode do
      get root_url
      assert_select "h1", text: /From idea to done/

      get new_user_registration_url
      assert_select "h2", text: "Create your account"

      get hire_url
      assert_select "h1", text: /You bring the problem/

      get privacy_url
      assert_select "h1", text: "Privacy Policy"

      get terms_url
      assert_select "h1", text: "Terms of Use"
    end
  end

  private

  def with_privacy_mode(&block)
    with_privacy_mode_value(true, &block)
  end

  def without_privacy_mode(&block)
    with_privacy_mode_value(false, &block)
  end

  def with_privacy_mode_value(value)
    setting = SiteSetting.current
    previous = setting.privacy_mode?
    setting.update!(privacy_mode: value)
    yield
  ensure
    setting&.update!(privacy_mode: previous)
  end
end
