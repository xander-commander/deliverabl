require "test_helper"

class Github::InitializeReadmeTest < ActiveSupport::TestCase
  FakeClient = Struct.new(:remote_file, :error, :lookups, :creates, keyword_init: true) do
    def repository_file(*)
      self.lookups = lookups.to_i + 1
      raise error if error
      raise Github::Client::NotFound, "not found" unless remote_file

      remote_file
    end

    def create_file(_installation, _owner, _name, path, content:, message:)
      raise error if error
      self.creates = Array(creates) << { path: path, content: content, message: message }
      { "content" => { "path" => path } }
    end
  end

  setup do
    @user = users(:one)
    @project = @user.projects.create!(name: "Repository README", project_kind: :personal_project)
    @installation = @user.github_installations.create!(
      installation_id: 8_001,
      account_id: 8_002,
      account_login: "alex-gh",
      account_type: "User",
      repository_selection: "all",
      permissions: { "contents" => "write" }
    )
    @repository = @project.create_github_repository!(
      github_installation: @installation,
      repository_id: 8_003,
      owner: "alex-gh",
      name: "repository-readme",
      html_url: "https://github.com/alex-gh/repository-readme",
      private: true,
      source: :created
    )
  end

  test "waits without contacting GitHub until finalized generated requirements exist" do
    client = FakeClient.new

    assert_equal :awaiting_requirements, Github::InitializeReadme.new(repository: @repository, client: client).call
    assert_equal 0, client.lookups.to_i
    assert_empty Array(client.creates)
    assert_predicate @repository.reload, :readme_status_awaiting_requirements?
  end

  test "initialization is idempotent and creates only one commit" do
    attach_requirements("## Project overview\n\nA repository documentation application.")
    client = FakeClient.new
    service = Github::InitializeReadme.new(repository: @repository, client: client)

    assert_equal :initialized, service.call
    assert_equal :complete, service.call
    assert_equal 1, client.lookups
    assert_equal 1, client.creates.size
    assert_equal "Initialize project README", client.creates.sole.fetch(:message)
  end

  test "never overwrites a README that already exists remotely" do
    attach_requirements("## Project overview\n\nA repository documentation application.")
    client = FakeClient.new(remote_file: { "sha" => "customer-version" })

    assert_equal :complete, Github::InitializeReadme.new(repository: @repository, client: client).call
    assert_empty Array(client.creates)
    assert_predicate @repository.reload, :readme_status_readme_already_present?
    assert_nil @repository.readme_initialized_at
  end

  test "selected repositories are never inspected or modified" do
    @repository.update!(source: :selected, readme_status: :awaiting_requirements)
    attach_requirements("## Project overview\n\nA repository documentation application.")
    client = FakeClient.new

    assert_equal :not_applicable, Github::InitializeReadme.new(repository: @repository, client: client).call
    assert_equal 0, client.lookups.to_i
    assert_empty Array(client.creates)
    assert_predicate @repository.reload, :readme_status_not_applicable?
  end

  private

  def attach_requirements(document)
    @project.resources.attach(io: StringIO.new(document), filename: "requirements.md", content_type: "text/markdown")
    @project.resources.attachments.order(:created_at, :id).last.update!(resource_type: "requirements")
  end
end
