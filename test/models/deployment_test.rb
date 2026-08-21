require "test_helper"

class DeploymentTest < ActiveSupport::TestCase
  test "belongs to exactly one autonomous build" do
    build = projects(:public_website).create_autonomous_build!(state: :deploying)
    deployment = build.create_deployment!(provider: :render)

    assert_equal build, deployment.autonomous_build
    assert_equal deployment, build.reload.deployment
  end

  test "healthy? requires both a live status and a recorded health check" do
    build = projects(:public_website).create_autonomous_build!(state: :deploying)
    deployment = build.create_deployment!(provider: :render, status: :provisioning)

    assert_not deployment.healthy?

    deployment.update!(status: :live)
    assert_not deployment.healthy?

    deployment.update!(health_checked_at: Time.current)
    assert deployment.healthy?
  end
end
