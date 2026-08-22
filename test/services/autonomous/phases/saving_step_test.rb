require "test_helper"

class Autonomous::Phases::SavingStepTest < ActiveSupport::TestCase
  class FakeEnvironment
    attr_reader :push_calls

    def initialize(status: :ready)
      @status = status
      @push_calls = []
    end

    def connect!(external_id) = @connected_to = external_id
    def status = @status
    def commit_and_push!(message:, installation_token:, branch:)
      @push_calls << { message: message, installation_token: installation_token, branch: branch }
    end
  end

  def build_with_repo_and_milestone(build_environment_status: :ready)
    project = Project.create!(creator: users(:one), name: "Saving test #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    installation = users(:one).github_installations.create!(
      installation_id: SecureRandom.random_number(1_000_000), account_id: 1, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {}
    )
    project.create_github_repository!(github_installation: installation, repository_id: SecureRandom.random_number(1_000_000), owner: "alex-gh", name: project.suggested_repository_name, html_url: "https://github.com/alex-gh/x", private: true, source: :created)
    milestone = project.milestones.create!(name: "Authentication", position: 1, status: :current)
    milestone.milestone_items.create!(name: "Build login", position: 1, completed: false)
    build = project.create_autonomous_build!(state: :saving_step, current_milestone: milestone)
    build.create_build_environment!(provider: :codespace, status: build_environment_status, repo_full_name: "alex-gh/#{project.suggested_repository_name}", branch: "main", external_id: "space-1")
    build
  end

  def handler_for(build, environment, github_client: fake_github_client)
    stub_class = Class.new
    stub_class.define_singleton_method(:new) { |**_kwargs| environment }
    Autonomous::Phases::SavingStep.new(build, environment_class: stub_class, github_client: github_client)
  end

  def fake_github_client
    client = Object.new
    calls = []
    client.define_singleton_method(:scoped_installation_token) { |_installation| "scoped-token" }
    client.define_singleton_method(:merge_branch) do |_installation, owner, name, base:, head:|
      calls << { owner: owner, name: name, base: base, head: head }
      :merged
    end
    client.define_singleton_method(:merge_calls) { calls }
    client.define_singleton_method(:branch_head_sha) { |_installation, _owner, _name, branch:| "sha-after-merge" }
    client
  end

  test "retries when there is no current milestone, repo, or build environment" do
    project = Project.create!(creator: users(:one), name: "No milestone #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    build = project.create_autonomous_build!(state: :saving_step)

    assert_equal :retry, Autonomous::Phases::SavingStep.new(build).call
  end

  test "retries while the environment is not yet ready" do
    build = build_with_repo_and_milestone(build_environment_status: :provisioning)

    result = handler_for(build, FakeEnvironment.new(status: :provisioning)).call

    assert_equal :retry, result
  end

  test "pushes to a deliverabl build branch, merges it to the default branch, marks items complete, and advances once no milestones remain" do
    build = build_with_repo_and_milestone
    environment = FakeEnvironment.new
    github_client = fake_github_client

    result = handler_for(build, environment, github_client: github_client).call

    assert_equal :advance, result
    assert_equal 1, environment.push_calls.size
    assert_equal "deliverabl/build-#{build.id}", environment.push_calls.first[:branch]
    assert_equal "scoped-token", environment.push_calls.first[:installation_token]
    assert_equal 1, github_client.merge_calls.size
    assert_equal "main", github_client.merge_calls.first[:base]
    assert_equal "deliverabl/build-#{build.id}", github_client.merge_calls.first[:head]
    assert build.reload.current_milestone.milestone_items.all?(&:completed?)
    assert build.reload.current_milestone.completed?
    assert_equal "sha-after-merge", build.reload.current_milestone.shipped_commit_sha
    assert_equal "deliverabl/build-#{build.id}", build.metadata["review_branch"]
  end

  test "loops back to building instead of advancing when another milestone is still incomplete" do
    build = build_with_repo_and_milestone
    build.project.milestones.create!(name: "Dashboard", position: 2, status: :upcoming)
    environment = FakeEnvironment.new
    github_client = fake_github_client

    result = handler_for(build, environment, github_client: github_client).call

    assert_equal :loop_milestone, result
    assert_equal 1, github_client.merge_calls.size
    assert build.reload.current_milestone.completed?
    assert_equal "deliverabl/build-#{build.id}", build.metadata["review_branch"]
  end

  test "retries on a merge conflict without marking items complete" do
    build = build_with_repo_and_milestone
    environment = FakeEnvironment.new
    github_client = fake_github_client
    github_client.define_singleton_method(:merge_branch) { |*, **| raise Github::Client::MergeConflict, "conflict" }

    result = handler_for(build, environment, github_client: github_client).call

    assert_equal :retry, result
    assert_not build.reload.current_milestone.milestone_items.any?(&:completed?)
  end

  test "retries on a Coding::Error without marking items complete" do
    build = build_with_repo_and_milestone
    failing_environment = Object.new
    def failing_environment.connect!(*) = nil
    def failing_environment.status = :ready
    def failing_environment.commit_and_push!(**) = raise Coding::WorkspaceError, "push rejected"
    stub_class = Class.new
    stub_class.define_singleton_method(:new) { |**_kwargs| failing_environment }
    github_client = Object.new
    def github_client.scoped_installation_token(_installation) = "scoped-token"
    handler = Autonomous::Phases::SavingStep.new(build, environment_class: stub_class, github_client: github_client)

    result = handler.call

    assert_equal :retry, result
    assert_not build.reload.current_milestone.milestone_items.any?(&:completed?)
  end
end
