require "test_helper"

class Autonomous::InspectGeneratedArtifactsTest < ActiveSupport::TestCase
  class FakeEnvironment
    def initialize(routes:, status: :ready) = (@routes, @status = routes, status)
    def connect!(external_id) = @connected_to = external_id
    def status = @status
    def read_file(_path) = @routes
    def write_file(*) = nil
    def run_command(_command) = Coding::ShellExecutor::Result.new(stdout: "", stderr: "", exit_status: 0)
    def search_code(_query) = ""
  end

  def project_with_requirements(text)
    project = Project.create!(creator: users(:one), name: "Artifacts test #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    project.resources.attach(io: StringIO.new(text), filename: "requirements.md", content_type: "text/markdown")
    project.resources.attachments.order(:created_at, :id).last.update!(resource_type: "requirements")
    project
  end

  def handler_for(build, environment)
    stub_class = Class.new
    stub_class.define_singleton_method(:new) { |**_kwargs| environment }
    Autonomous::InspectGeneratedArtifacts.new(build: build, environment_class: stub_class, github_client: Object.new)
  end

  test "is not applicable, and passes trivially, when requirements never mention exportable output" do
    project = project_with_requirements("## Core requirements\n\n- Users can sign in")
    build = project.create_autonomous_build!(state: :final_verification)

    result = Autonomous::InspectGeneratedArtifacts.new(build: build).call

    assert result[:passed]
    assert_not result[:applicable]
  end

  test "passes when requirements mention export and a matching route exists" do
    project = project_with_requirements("## Core requirements\n\n- Users can export their data as a CSV")
    installation = users(:one).github_installations.create!(
      installation_id: SecureRandom.random_number(1_000_000), account_id: 1, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {}
    )
    project.create_github_repository!(github_installation: installation, repository_id: SecureRandom.random_number(1_000_000), owner: "alex-gh", name: project.suggested_repository_name, html_url: "https://github.com/alex-gh/x", private: true, source: :created)
    build = project.create_autonomous_build!(state: :final_verification)
    build.create_build_environment!(provider: :codespace, status: :ready, repo_full_name: "alex-gh/x", branch: "main", external_id: "space-1")

    result = handler_for(build, FakeEnvironment.new(routes: "get 'export.csv', to: 'exports#show'")).call

    assert result[:passed]
    assert result[:applicable]
  end

  test "fails when requirements mention export but no matching route is found" do
    project = project_with_requirements("## Core requirements\n\n- Users can download a PDF invoice")
    installation = users(:one).github_installations.create!(
      installation_id: SecureRandom.random_number(1_000_000), account_id: 1, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {}
    )
    project.create_github_repository!(github_installation: installation, repository_id: SecureRandom.random_number(1_000_000), owner: "alex-gh", name: project.suggested_repository_name, html_url: "https://github.com/alex-gh/x", private: true, source: :created)
    build = project.create_autonomous_build!(state: :final_verification)
    build.create_build_environment!(provider: :codespace, status: :ready, repo_full_name: "alex-gh/x", branch: "main", external_id: "space-1")

    result = handler_for(build, FakeEnvironment.new(routes: "resources :projects")).call

    assert_not result[:passed]
    assert result[:applicable]
    assert_equal "no_export_route_found", result[:findings].sole["type"]
  end
end
