require "test_helper"

class ProjectSecretTest < ActiveSupport::TestCase
  test "encrypts the value at rest so the raw database column never holds plaintext" do
    secret = projects(:public_website).project_secrets.create!(kind: ProjectSecret::RAILS_MASTER_KEY, value: "super-secret-key")

    raw_value = ActiveRecord::Base.connection.select_value("SELECT value FROM project_secrets WHERE id = #{secret.id}")

    assert_not_equal "super-secret-key", raw_value
    assert_equal "super-secret-key", secret.reload.value
  end

  test "hides the plaintext value from inspect and other accidental output" do
    secret = projects(:public_website).project_secrets.create!(kind: ProjectSecret::RAILS_MASTER_KEY, value: "super-secret-key")

    assert_not_includes secret.inspect, "super-secret-key"
  end

  test "only one secret of a given kind per project" do
    project = projects(:public_website)
    project.project_secrets.create!(kind: ProjectSecret::RAILS_MASTER_KEY, value: "key-one")
    duplicate = project.project_secrets.build(kind: ProjectSecret::RAILS_MASTER_KEY, value: "key-two")

    assert_not duplicate.valid?
  end
end
