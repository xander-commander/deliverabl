require "test_helper"

class Autonomous::NotifyCustomerTest < ActiveSupport::TestCase
  test "sends the ready email and records customer_notified_at" do
    build = projects(:public_website).create_autonomous_build!(state: :ready, ready_at: Time.current)

    assert_difference -> { ActionMailer::Base.deliveries.size }, 1 do
      Autonomous::NotifyCustomer.new(build).call
    end

    assert build.reload.customer_notified_at.present?
  end

  test "is idempotent — never sends a second email once already notified" do
    build = projects(:public_website).create_autonomous_build!(state: :ready, ready_at: Time.current, customer_notified_at: Time.current)

    assert_no_difference -> { ActionMailer::Base.deliveries.size } do
      Autonomous::NotifyCustomer.new(build).call
    end
  end
end
