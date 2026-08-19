require "test_helper"

class GithubRepositoriesControllerTest < ActionDispatch::IntegrationTest
  FakeGithubClient = Struct.new(:repositories_result, :created_result, :installation_result, :error, :create_calls, keyword_init: true) do
    def configured? = true
    def installation_url(state:) = "https://github.com/apps/deliverabl-test/installations/new?state=#{state}"
    def repositories(_installation)
      raise error if error
      repositories_result || []
    end
    def create_repository(installation, name)
      raise error if error
      self.create_calls = create_calls.to_i + 1
      created_result || repository(name: name, owner: installation.account_login)
    end
    def exchange_code(_code) = { "access_token" => "github-user-secret", "expires_in" => 28_800, "refresh_token" => "github-refresh-secret", "refresh_token_expires_in" => 15_552_000 }
    def installation(id)
      installation_result || { "id" => id.to_i, "account" => { "id" => 77, "login" => "alex-gh", "type" => "User" }, "repository_selection" => "all", "permissions" => { "administration" => "write", "contents" => "write", "metadata" => "read" } }
    end
    def verify_installation_for_user!(*args) = true

    private

    def repository(name:, owner: "alex-gh", id: 991)
      { "id" => id, "name" => name, "full_name" => "#{owner}/#{name}", "owner" => { "login" => owner }, "html_url" => "https://github.com/#{owner}/#{name}", "default_branch" => "main", "private" => true }
    end
  end

  setup do
    @project = projects(:public_website)
    @user = users(:one)
    sign_in @user
  end

  test "owner can start GitHub App installation with one-time state" do
    fake = FakeGithubClient.new
    with_github_client(fake) do
      post connect_project_github_repository_url(@project)
    end

    assert_redirected_to %r{\Ahttps://github.com/apps/deliverabl-test/installations/new\?state=}
    assert_no_match(/project_id/, response.location)
  end

  test "callback rejects invalid state without persisting an installation" do
    assert_no_difference("GithubInstallation.count") do
      get github_app_callback_url, params: { state: "forged", code: "code", installation_id: 123 }
    end
    assert_redirected_to dashboard_url
    assert_equal "The GitHub connection expired or could not be verified. Please try again.", flash[:alert]
  end

  test "successful callback associates reusable installation with project owner and encrypts credentials" do
    fake = FakeGithubClient.new
    with_github_client(fake) do
      post connect_project_github_repository_url(@project)
      state = Rack::Utils.parse_query(URI(response.location).query).fetch("state")
      assert_difference("GithubInstallation.count", 1) do
        get github_app_callback_url, params: { state: state, code: "code", installation_id: 123 }
      end
    end

    installation = GithubInstallation.last
    assert_equal @user, installation.user
    assert_equal "alex-gh", installation.account_login
    assert_equal "github-user-secret", installation.user_access_token
    assert_not_includes installation.user_access_token_ciphertext, "github-user-secret"
    assert_redirected_to project_github_repository_url(@project, github_installation_id: installation.signed_id(purpose: :github_setup))
  end

  test "canceled authorization returns to recoverable setup" do
    fake = FakeGithubClient.new
    with_github_client(fake) do
      post connect_project_github_repository_url(@project)
      state = Rack::Utils.parse_query(URI(response.location).query).fetch("state")
      get github_app_callback_url, params: { state: state, error: "access_denied" }
    end
    assert_redirected_to project_github_repository_url(@project)
    assert_match(/canceled/, flash[:alert])
  end

  test "denied required permissions do not persist a false connection" do
    denied = { "id" => 123, "account" => { "id" => 77, "login" => "alex-gh", "type" => "User" }, "repository_selection" => "all", "permissions" => { "contents" => "read" } }
    fake = FakeGithubClient.new(installation_result: denied)
    with_github_client(fake) do
      post connect_project_github_repository_url(@project)
      state = Rack::Utils.parse_query(URI(response.location).query).fetch("state")
      assert_no_difference("GithubInstallation.count") do
        get github_app_callback_url, params: { state: state, code: "code", installation_id: 123 }
      end
    end
    assert_redirected_to project_github_repository_url(@project)
    assert_match(/needs repository administration and contents access/, flash[:alert])
  end

  test "creates a private repository using normalized or edited project name" do
    installation = create_installation
    fake = FakeGithubClient.new
    with_github_client(fake) do
      assert_difference("GithubRepository.count", 1) do
        post project_github_repository_url(@project), params: { github_installation_id: reference(installation), repository_name: "My Edited Repo!" }
      end
    end

    repository = @project.reload.github_repository
    assert_equal "my-edited-repo", repository.name
    assert repository.private?
    assert repository.created?
    assert_equal 1, fake.create_calls
  end

  test "double submission returns existing association without creating twice" do
    installation = create_installation
    fake = FakeGithubClient.new
    with_github_client(fake) do
      2.times { post project_github_repository_url(@project), params: { github_installation_id: reference(installation), repository_name: "website-refresh" } }
    end
    assert_equal 1, GithubRepository.where(project: @project).count
    assert_equal 1, fake.create_calls
  end

  test "duplicate name offers a simple alternative and remains retryable" do
    installation = create_installation
    fake = FakeGithubClient.new(error: Github::Client::RepositoryNameTaken.new("That repository name is already in use. Try another name."))
    with_github_client(fake) do
      post project_github_repository_url(@project), params: { github_installation_id: reference(installation), repository_name: "website-refresh" }
    end
    assert_response :unprocessable_content
    assert_select "input[name='repository_name'][value='website-refresh-app']"
    assert_nil @project.reload.github_repository
  end

  test "can select only an accessible private existing repository" do
    installation = create_installation
    existing = { "id" => 42, "name" => "existing", "full_name" => "alex-gh/existing", "owner" => { "login" => "alex-gh" }, "html_url" => "https://github.com/alex-gh/existing", "default_branch" => "main", "private" => true }
    fake = FakeGithubClient.new(repositories_result: [ existing ])
    with_github_client(fake) do
      post select_project_github_repository_url(@project), params: { github_installation_id: reference(installation), repository_id: 42 }
    end
    assert_equal "existing", @project.reload.github_repository.name
    assert @project.github_repository.selected?
  end

  test "cannot manage another user's project or installation" do
    other_installation = create_installation(user: users(:two), installation_id: 999, account_id: 888)
    assert_no_difference("GithubRepository.count") do
      post project_github_repository_url(@project), params: { github_installation_id: reference(other_installation), repository_name: "stolen" }
    end
    assert_response :not_found

    sign_out @user
    sign_in users(:two)
    get project_github_repository_url(@project)
    assert_response :not_found
  end

  test "revoked installation becomes recoverably disconnected" do
    installation = create_installation
    fake = FakeGithubClient.new(error: Github::Client::Unauthorized.new("GitHub access has expired or was revoked. Reconnect and try again."))
    with_github_client(fake) { get project_github_repository_url(@project) }
    assert_response :success
    assert_predicate installation.reload, :revoked_at?
    assert_select "button", text: "Connect GitHub"
    assert_match(/revoked/, response.body)
  end

  test "revoked installation never claims an associated repository is connected" do
    installation = create_installation
    @project.create_github_repository!(github_installation: installation, repository_id: 44, owner: "alex-gh", name: "website-refresh", html_url: "https://github.com/alex-gh/website-refresh", private: true)
    installation.mark_revoked!

    get project_github_repository_url(@project)
    assert_response :success
    assert_select "[data-testid='github-repository-disconnected']", text: /GitHub disconnected.*repository and code are still/m
    assert_select "[data-testid='github-repository-connected']", count: 0
  end

  test "tokens and internal installation identifiers are not rendered" do
    installation = create_installation
    fake = FakeGithubClient.new
    with_github_client(fake) { get project_github_repository_url(@project) }
    assert_response :success
    assert_no_match(/github-user-secret|github-refresh-secret/, response.body)
    assert_no_match(/#{installation.installation_id}/, response.body)
  end

  test "disconnect removes only Deliverabl association" do
    installation = create_installation
    repository = @project.create_github_repository!(github_installation: installation, repository_id: 44, owner: "alex-gh", name: "website-refresh", html_url: "https://github.com/alex-gh/website-refresh", private: true)
    assert_difference("GithubRepository.count", -1) { delete project_github_repository_url(@project) }
    assert_redirected_to project_github_repository_url(@project)
    assert GithubInstallation.exists?(installation.id)
    assert_match(/remain in your GitHub account/, flash[:notice])
  end

  private

  def create_installation(user: @user, installation_id: 123, account_id: 77)
    user.github_installations.create!(installation_id: installation_id, account_id: account_id, account_login: user == @user ? "alex-gh" : "jamie-gh", account_type: "User", repository_selection: "all", permissions: { "administration" => "write" }, user_access_token: "github-user-secret", refresh_token: "github-refresh-secret")
  end

  def reference(installation)
    installation.signed_id(purpose: :github_setup)
  end

  def with_github_client(fake)
    original_new = Github::Client.method(:new)
    Github::Client.define_singleton_method(:new) { |*| fake }
    yield
  ensure
    Github::Client.define_singleton_method(:new, original_new)
  end
end
