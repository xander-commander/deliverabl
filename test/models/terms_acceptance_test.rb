require "test_helper"

class TermsAcceptanceTest < ActiveSupport::TestCase
  test "record! creates a new acceptance with the current time" do
    acceptance = TermsAcceptance.record!(user: users(:one), kind: "terms_and_privacy")

    assert acceptance.persisted?
    assert_in_delta Time.current, acceptance.accepted_at, 2.seconds
  end

  test "record! is idempotent — re-accepting updates the timestamp instead of duplicating" do
    first = TermsAcceptance.record!(user: users(:one), kind: "terms_and_privacy")
    travel 1.day do
      second = TermsAcceptance.record!(user: users(:one), kind: "terms_and_privacy")

      assert_equal first.id, second.id
      assert_equal 1, users(:one).terms_acceptances.where(kind: "terms_and_privacy").count
      assert second.accepted_at > first.accepted_at
    end
  end

  test "only one acceptance per kind per user" do
    # users(:one) already has a terms_and_privacy fixture — use its existing row
    # rather than creating a second one, which would fail before the assertion.
    duplicate = users(:one).terms_acceptances.build(kind: :terms_and_privacy, accepted_at: Time.current)

    assert_not duplicate.valid?
  end
end
