require "test_helper"

class Autonomous::Phases::FinalVerificationTest < ActiveSupport::TestCase
  def with_stubbed_audit(passed:)
    original = Autonomous::RunFinalAudit.instance_method(:call)
    Autonomous::RunFinalAudit.define_method(:call) { { passed: passed, report: nil } }
    yield
  ensure
    Autonomous::RunFinalAudit.define_method(:call, original)
  end

  test "retries when there is no live deployment yet" do
    build = projects(:public_website).create_autonomous_build!(state: :final_verification)

    assert_equal :retry, Autonomous::Phases::FinalVerification.new(build).call
  end

  test "retries when the deployment exists but is not live" do
    build = projects(:public_website).create_autonomous_build!(state: :final_verification)
    build.create_deployment!(provider: :render, external_service_id: "srv-1", status: :provisioning, url: "https://app.onrender.com")

    assert_equal :retry, Autonomous::Phases::FinalVerification.new(build).call
  end

  test "advances, records ready_at, and notifies the customer once when the audit passes" do
    build = projects(:public_website).create_autonomous_build!(state: :final_verification)
    build.create_deployment!(provider: :render, external_service_id: "srv-1", status: :live, url: "https://app.onrender.com")

    result = with_stubbed_audit(passed: true) { Autonomous::Phases::FinalVerification.new(build).call }

    assert_equal :advance, result
    assert build.reload.ready_at.present?
    assert build.customer_notified_at.present?
  end

  test "retries without notifying the customer when the audit fails" do
    build = projects(:public_website).create_autonomous_build!(state: :final_verification)
    build.create_deployment!(provider: :render, external_service_id: "srv-1", status: :live, url: "https://app.onrender.com")

    result = with_stubbed_audit(passed: false) { Autonomous::Phases::FinalVerification.new(build).call }

    assert_equal :retry, result
    assert_nil build.reload.ready_at
    assert_nil build.customer_notified_at
  end
end
