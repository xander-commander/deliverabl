require "test_helper"

class BuildEnvironmentTest < ActiveSupport::TestCase
  def build(attributes = {})
    project = Project.create!(creator: users(:one), name: "Build env test #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    project.create_autonomous_build!(state: :preparing).create_build_environment!(
      { provider: :codespace, status: :provisioning, repo_full_name: "alex-gh/demo-app", branch: "main" }.merge(attributes)
    )
  end

  test "reusable? is true for provisioning, ready, or suspended environments that aren't stale" do
    assert build(status: :provisioning, last_used_at: Time.current).reusable?
    assert build(status: :ready, last_used_at: Time.current).reusable?
    assert build(status: :suspended, last_used_at: Time.current).reusable?
    assert_not build(status: :terminated, last_used_at: Time.current).reusable?
    assert_not build(status: :failed, last_used_at: Time.current).reusable?
  end

  test "reusable? is false once stale, even in an otherwise reusable status" do
    environment = build(status: :ready, last_used_at: 1.hour.ago)

    assert environment.stale?
    assert_not environment.reusable?
  end

  test "touch_used! refreshes last_used_at" do
    environment = build(last_used_at: 1.hour.ago)

    environment.touch_used!

    assert_in_delta Time.current, environment.reload.last_used_at, 2.seconds
  end
end
