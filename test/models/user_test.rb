require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "the first user becomes an admin" do
    User.destroy_all

    user = User.create!(
      full_name: "First User",
      username: "first_user",
      email: "first@example.com",
      password: "password123456789",
      terms_accepted: "1"
    )

    assert user.admin?
  end

  test "demo accounts do not prevent the first real user from becoming an admin" do
    User.destroy_all
    now = Time.current
    User.insert_all!([ {
      full_name: "Demo Builder",
      username: "demo_bootstrap",
      email: "demo-bootstrap@example.test",
      encrypted_password: "",
      time_zone: "Pacific Time (US & Canada)",
      terms_accepted_at: now,
      terms_version: User::CURRENT_TERMS_VERSION,
      role: User.roles.fetch("member"),
      demo_account: true,
      demo_expires_at: 1.hour.from_now,
      created_at: now,
      updated_at: now
    } ])

    user = User.create!(
      full_name: "First Real User",
      username: "first_real_user",
      email: "first-real-user@example.com",
      password: "password123456789",
      terms_accepted: "1"
    )

    assert user.admin?
  end

  test "records the current terms version when accepted" do
    user = User.new(
      full_name: "Taylor Rivera",
      username: "taylor_rivera",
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

  test "username is normalized and must be available" do
    user = User.new(full_name: "Another Alex", username: " ALEX ", email: "another-alex@example.com", password: "password123456789", terms_accepted: "1")

    assert_not user.valid?
    assert_equal "alex", user.username
    assert_includes user.errors[:username], "has already been taken"
  end

  test "time zone must be recognized" do
    user = users(:one)
    user.time_zone = "Moon Base Time"

    assert_not user.valid?
    assert user.errors[:time_zone].present?
  end

  test "every member requires a name" do
    member = User.new(
      username: "client_user",
      email: "client@example.com",
      password: "password",
      password_confirmation: "password",
      terms_accepted: "1"
    )

    assert_not member.valid?
    assert_includes member.errors[:full_name], "can't be blank"
  end

  test "member keeps shared project access after changing email" do
    member = users(:two)
    member.update!(email: "jamie-new@example.com")

    assert_equal "jamie-new@example.com", projects(:private_app).reload.client_email
    assert_includes member.accessible_projects, projects(:private_app)
  end

  test "member can access both created and shared projects" do
    member = users(:two)
    owned = member.projects.create!(name: "Owned", project_kind: :personal_project)

    assert_includes member.accessible_projects, owned
    assert_includes member.accessible_projects, projects(:private_app)
    assert_includes member.shared_projects, projects(:private_app)
  end
end
