require "test_helper"

class Github::RefreshReadmeTest < ActiveSupport::TestCase
  FakeClient = Struct.new(:remote_file, :creates, keyword_init: true) do
    def repository_file(*)
      raise Github::Client::NotFound, "not found" unless remote_file

      remote_file
    end

    def create_file(_installation, _owner, _name, path, content:, message:, sha: nil)
      self.creates = Array(creates) << { path: path, content: content, message: message, sha: sha }
      { "content" => { "path" => path } }
    end
  end

  setup do
    @user = users(:one)
    @project = @user.projects.create!(name: "Refresh README", project_kind: :personal_project)
    @installation = @user.github_installations.create!(
      installation_id: 8_101, account_id: 8_102, account_login: "alex-gh",
      account_type: "User", repository_selection: "all", permissions: { "contents" => "write" }
    )
    @repository = @project.create_github_repository!(
      github_installation: @installation, repository_id: 8_103, owner: "alex-gh",
      name: "refresh-readme", html_url: "https://github.com/alex-gh/refresh-readme", private: true, source: :created
    )
  end

  test "waits without contacting GitHub until finalized generated requirements exist" do
    client = FakeClient.new

    assert_equal :awaiting_requirements, Github::RefreshReadme.new(repository: @repository, client: client).call
    assert_empty Array(client.creates)
  end

  test "overwrites an existing README by passing its current sha" do
    attach_requirements("## Project overview\n\nA repository documentation application.")
    client = FakeClient.new(remote_file: { "sha" => "starter-template-version" })

    assert_equal :refreshed, Github::RefreshReadme.new(repository: @repository, client: client).call

    creation = client.creates.sole
    assert_equal "README.md", creation[:path]
    assert_equal "starter-template-version", creation[:sha]
    assert_includes creation[:content], "A repository documentation application."
  end

  test "creates the file without a sha when no README exists remotely yet" do
    attach_requirements("## Project overview\n\nA repository documentation application.")
    client = FakeClient.new

    assert_equal :refreshed, Github::RefreshReadme.new(repository: @repository, client: client).call

    assert_nil client.creates.sole[:sha]
  end

  private

  def attach_requirements(document)
    @project.resources.attach(io: StringIO.new(document), filename: "requirements.md", content_type: "text/markdown")
    @project.resources.attachments.order(:created_at, :id).last.update!(resource_type: "requirements")
  end
end
