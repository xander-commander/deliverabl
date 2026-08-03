require "test_helper"

class UserTest < ActiveSupport::TestCase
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
end
