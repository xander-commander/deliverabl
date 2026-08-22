require "test_helper"

class Autonomous::RollbackMilestoneTest < ActiveSupport::TestCase
  def fake_github_client
    client = Object.new
    calls = []
    client.define_singleton_method(:update_branch_ref) do |_installation, owner, name, branch:, sha:|
      calls << { owner: owner, name: name, branch: branch, sha: sha }
    end
    client.define_singleton_method(:calls) { calls }
    client
  end

  def project_with_repo_and_environment
    project = Project.create!(creator: users(:one), name: "Rollback test #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    installation = users(:one).github_installations.create!(
      installation_id: SecureRandom.random_number(1_000_000), account_id: 1, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {}
    )
    project.create_github_repository!(github_installation: installation, repository_id: SecureRandom.random_number(1_000_000), owner: "alex-gh", name: project.suggested_repository_name, html_url: "https://github.com/alex-gh/x", private: true, source: :created)
    build = project.create_autonomous_build!(state: :ready)
    build.create_build_environment!(provider: :codespace, status: :ready, repo_full_name: "alex-gh/#{project.suggested_repository_name}", branch: "master", external_id: "space-1")
    project
  end

  test "force-moves the default branch back to the milestone's recorded commit" do
    project = project_with_repo_and_environment
    milestone = project.milestones.create!(name: "Auth", position: 1, status: :completed, shipped_commit_sha: "abc123")
    github_client = fake_github_client

    Autonomous::RollbackMilestone.new(milestone: milestone, github_client: github_client).call

    call = github_client.calls.sole
    assert_equal "alex-gh", call[:owner]
    assert_equal "master", call[:branch]
    assert_equal "abc123", call[:sha]
  end

  test "nudges the connected Railway service to redeploy after resetting the branch" do
    project = project_with_repo_and_environment
    milestone = project.milestones.create!(name: "Auth", position: 1, status: :completed, shipped_commit_sha: "abc123")
    project.autonomous_build.create_deployment!(provider: :railway, external_service_id: "srv-1", status: :live, metadata: { "railway_project_id" => "proj-1", "railway_environment_id" => "env-1" })

    deploy_calls = []
    fake_provider = Object.new
    fake_provider.define_singleton_method(:deploy!) { |id, metadata: {}| deploy_calls << { id: id, metadata: metadata } }

    Autonomous::RollbackMilestone.new(milestone: milestone, github_client: fake_github_client, provider: fake_provider).call

    assert_equal [ { id: "srv-1", metadata: { "railway_project_id" => "proj-1", "railway_environment_id" => "env-1" } } ], deploy_calls
  end

  test "raises when the milestone has no recorded shipped state" do
    project = project_with_repo_and_environment
    milestone = project.milestones.create!(name: "Auth", position: 1, status: :completed)

    assert_raises(Autonomous::RollbackMilestone::NoShippedStateError) do
      Autonomous::RollbackMilestone.new(milestone: milestone, github_client: fake_github_client).call
    end
  end

  test "raises when the project has no connected repository yet" do
    project = Project.create!(creator: users(:one), name: "No repo #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    milestone = project.milestones.create!(name: "Auth", position: 1, status: :completed, shipped_commit_sha: "abc123")

    assert_raises(Autonomous::RollbackMilestone::NoShippedStateError) do
      Autonomous::RollbackMilestone.new(milestone: milestone, github_client: fake_github_client).call
    end
  end
end
