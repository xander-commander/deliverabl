require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "the first user becomes an admin" do
    User.destroy_all

    user = User.create!(
      full_name: "First User",
      email: "first@example.com",
      password: "password123456789",
      terms_accepted: "1"
    )

    assert user.admin?
  end

  test "records the current terms version when accepted" do
    user = User.new(
      full_name: "Taylor Rivera",
      email: "taylor@example.com",
      password: "securepassword123",
      password_confirmation: "securepassword123",
      terms_accepted: "1"
    )

    assert user.valid?
    assert user.terms_accepted_at.present?
    assert_equal User::CURRENT_TERMS_VERSION, user.terms_version
  end

  test "requires a full name and terms acceptance" do
    user = User.new(
      email: "missing-fields@example.com",
      password: "securepassword123",
      password_confirmation: "securepassword123"
    )

    assert_not user.valid?
    assert_includes user.errors[:full_name], "can't be blank"
    assert user.errors[:terms_accepted].present?
  end

  test "creator display name uses first name and last initial" do
    assert_equal "Alex M.", users(:one).display_name
  end

  test "client does not require a name" do
    client = User.new(
      email: "client@example.com",
      password: "password",
      password_confirmation: "password",
      role: :client,
      terms_accepted: "1"
    )

    assert client.valid?
  end

  test "client keeps private project access after changing email" do
    client = users(:two)
    client.update!(email: "jamie-new@example.com")

    assert_equal "jamie-new@example.com", projects(:private_app).reload.client_email
    assert_includes client.accessible_projects, projects(:private_app)
  end
end
