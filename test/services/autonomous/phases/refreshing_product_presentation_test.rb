require "test_helper"

class Autonomous::Phases::RefreshingProductPresentationTest < ActiveSupport::TestCase
  FakeGithubClient = Struct.new(:remote_file, :creates, :error, keyword_init: true) do
    def repository_file(*)
      raise Github::Client::NotFound, "not found" unless remote_file

      remote_file
    end

    def create_file(_installation, _owner, _name, path, content:, message:, sha: nil)
      raise error if error

      self.creates = Array(creates) << { path: path, content: content, message: message, sha: sha }
      { "content" => { "path" => path } }
    end
  end

  def build_with_repo_and_requirements
    project = Project.create!(creator: users(:one), name: "Presentation refresh #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    installation = users(:one).github_installations.create!(
      installation_id: SecureRandom.random_number(1_000_000), account_id: 1, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {}
    )
    project.create_github_repository!(github_installation: installation, repository_id: SecureRandom.random_number(1_000_000), owner: "alex-gh", name: project.suggested_repository_name, html_url: "https://github.com/alex-gh/x", private: true, source: :created)
    project.resources.attach(io: StringIO.new("## Project overview\n\nA sample project."), filename: "requirements.md", content_type: "text/markdown")
    project.resources.attachments.order(:created_at, :id).last.update!(resource_type: "requirements")
    project.create_autonomous_build!(state: :refreshing_product_presentation)
  end

  test "retries when there is no GitHub repository yet" do
    project = Project.create!(creator: users(:one), name: "No repo #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    build = project.create_autonomous_build!(state: :refreshing_product_presentation)

    assert_equal :retry, Autonomous::Phases::RefreshingProductPresentation.new(build, github_client: FakeGithubClient.new).call
  end

  test "retries while finalized requirements are not yet available" do
    project = Project.create!(creator: users(:one), name: "No requirements #{SecureRandom.hex(4)}", client_name: "Demo", project_kind: :personal_project)
    installation = users(:one).github_installations.create!(
      installation_id: SecureRandom.random_number(1_000_000), account_id: 1, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {}
    )
    project.create_github_repository!(github_installation: installation, repository_id: SecureRandom.random_number(1_000_000), owner: "alex-gh", name: project.suggested_repository_name, html_url: "https://github.com/alex-gh/x", private: true, source: :created)
    build = project.create_autonomous_build!(state: :refreshing_product_presentation)

    result = Autonomous::Phases::RefreshingProductPresentation.new(build, github_client: FakeGithubClient.new).call

    assert_equal :retry, result
  end

  test "refreshes the README, records metadata, and advances" do
    build = build_with_repo_and_requirements
    client = FakeGithubClient.new(remote_file: { "sha" => "starter-template-version" })

    result = Autonomous::Phases::RefreshingProductPresentation.new(build, github_client: client).call

    assert_equal :advance, result
    assert_equal 1, client.creates.size
    assert_equal "starter-template-version", client.creates.sole[:sha]
    assert build.reload.metadata["readme_refreshed_at"].present?
  end

  test "retries on a Github::Client::Error" do
    build = build_with_repo_and_requirements
    client = FakeGithubClient.new(error: Github::Client::Error.new("rate limited"))

    result = Autonomous::Phases::RefreshingProductPresentation.new(build, github_client: client).call

    assert_equal :retry, result
    assert_nil build.reload.metadata["readme_refreshed_at"]
  end
end
