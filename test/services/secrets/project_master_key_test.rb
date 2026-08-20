require "test_helper"

class Secrets::ProjectMasterKeyTest < ActiveSupport::TestCase
  test "generates a cryptographically random key, not something an AI model produced" do
    key = Secrets::ProjectMasterKey.fetch_or_create!(projects(:public_website))

    assert_match(/\A[0-9a-f]{64}\z/, key)
  end

  test "is idempotent: fetching twice returns the same key without creating a second row" do
    project = projects(:public_website)

    first = Secrets::ProjectMasterKey.fetch_or_create!(project)
    assert_no_difference -> { ProjectSecret.count } do
      second = Secrets::ProjectMasterKey.fetch_or_create!(project)
      assert_equal first, second
    end
  end

  test "each project gets its own distinct key" do
    key_one = Secrets::ProjectMasterKey.fetch_or_create!(projects(:public_website))
    key_two = Secrets::ProjectMasterKey.fetch_or_create!(projects(:private_app))

    assert_not_equal key_one, key_two
  end

  test "one project can never retrieve another project's key" do
    project_a = projects(:public_website)
    project_b = projects(:private_app)
    key_a = Secrets::ProjectMasterKey.fetch_or_create!(project_a)
    Secrets::ProjectMasterKey.fetch_or_create!(project_b)

    stored_for_a = project_a.project_secrets.find_by(kind: ProjectSecret::RAILS_MASTER_KEY).value
    assert_equal key_a, stored_for_a
    assert_equal 1, project_a.project_secrets.where(kind: ProjectSecret::RAILS_MASTER_KEY).count
  end

  test "rotate! replaces the stored key with a new one" do
    project = projects(:public_website)
    original = Secrets::ProjectMasterKey.fetch_or_create!(project)

    rotated = Secrets::ProjectMasterKey.rotate!(project)

    assert_not_equal original, rotated
    assert_equal 1, project.project_secrets.where(kind: ProjectSecret::RAILS_MASTER_KEY).count
  end

  test "destroy! removes the stored key" do
    project = projects(:public_website)
    Secrets::ProjectMasterKey.fetch_or_create!(project)

    Secrets::ProjectMasterKey.destroy!(project)

    assert_empty project.project_secrets.where(kind: ProjectSecret::RAILS_MASTER_KEY)
  end

  test "destroying a project cleans up its secrets" do
    project = Project.create!(creator: users(:one), name: "Temp secret project", client_name: "Temp", project_kind: :personal_project)
    Secrets::ProjectMasterKey.fetch_or_create!(project)

    assert_difference -> { ProjectSecret.count }, -1 do
      project.destroy!
    end
  end
end
