require "test_helper"

class Autonomous::VerifyRequirementsCoverageTest < ActiveSupport::TestCase
  class FakeEnvironment
    def initialize(status: :ready) = @status = status
    def connect!(external_id) = @connected_to = external_id
    def status = @status
    def read_file(_path) = "Rails.application.routes.draw do\n  resource :session\nend\n"
    def write_file(*) = nil
    def run_command(_command) = Coding::ShellExecutor::Result.new(stdout: "app/models/session.rb\n", stderr: "", exit_status: 0)
    def search_code(_query) = ""
  end

  FakeAiClient = Struct.new(:payload) do
    def generate(**) = Ai::Client::Result.new(data: payload, response_id: "resp_1")
  end

  def build_with_repo_and_requirements
    project = Project.create!(creator: users(:one), name: "Coverage test #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    installation = users(:one).github_installations.create!(
      installation_id: SecureRandom.random_number(1_000_000), account_id: 1, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {}
    )
    project.create_github_repository!(github_installation: installation, repository_id: SecureRandom.random_number(1_000_000), owner: "alex-gh", name: project.suggested_repository_name, html_url: "https://github.com/alex-gh/x", private: true, source: :created)
    project.resources.attach(io: StringIO.new("## Core requirements\n\n- Users can sign in"), filename: "requirements.md", content_type: "text/markdown")
    project.resources.attachments.order(:created_at, :id).last.update!(resource_type: "requirements")
    build = project.create_autonomous_build!(state: :final_verification)
    build.create_build_environment!(provider: :codespace, status: :ready, repo_full_name: "alex-gh/x", branch: "main", external_id: "space-1")
    build
  end

  def handler_for(build, environment, ai_client)
    stub_class = Class.new
    stub_class.define_singleton_method(:new) { |**_kwargs| environment }
    Autonomous::VerifyRequirementsCoverage.new(build: build, environment_class: stub_class, github_client: Object.new, ai_client: ai_client)
  end

  test "fails without contacting the environment when there are no finalized requirements" do
    project = Project.create!(creator: users(:one), name: "No reqs #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    build = project.create_autonomous_build!(state: :final_verification)

    result = Autonomous::VerifyRequirementsCoverage.new(build: build).call

    assert_not result[:passed]
    assert_equal "requirements_missing", result[:findings].sole["type"]
  end

  test "passes when every identified capability is confirmed" do
    build = build_with_repo_and_requirements
    ai_client = FakeAiClient.new({ "results" => [ { "capability" => "sign in", "satisfied" => true, "reasoning" => "session resource exists" } ] })

    result = handler_for(build, FakeEnvironment.new, ai_client).call

    assert result[:passed]
    assert_empty result[:findings]
  end

  test "fails and reports the specific capability when one is not confirmed" do
    build = build_with_repo_and_requirements
    ai_client = FakeAiClient.new({ "results" => [ { "capability" => "password reset", "satisfied" => false, "reasoning" => "no matching route" } ] })

    result = handler_for(build, FakeEnvironment.new, ai_client).call

    assert_not result[:passed]
    assert_includes result[:findings].sole["detail"], "password reset"
  end

  test "does not fake a pass when the environment is unreachable" do
    build = build_with_repo_and_requirements
    ai_client = FakeAiClient.new({ "results" => [] })

    result = handler_for(build, FakeEnvironment.new(status: :provisioning), ai_client).call

    assert_not result[:passed]
    assert_equal "requirements_coverage_unavailable", result[:findings].sole["type"]
  end
end
