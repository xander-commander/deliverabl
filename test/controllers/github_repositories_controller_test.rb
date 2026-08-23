require "test_helper"

class GithubRepositoriesControllerTest < ActionDispatch::IntegrationTest
  FakeGithubClient = Struct.new(:repositories_result, :created_result, :installation_result, :user_installations_result, :error, :create_calls, :revoke_calls, :file_result, :file_error, :file_calls, :created_files, keyword_init: true) do
    def configured? = true
    def installation_url(state:) = "https://github.com/apps/deliverabl-test/installations/new?state=#{state}"
    def authorization_url(state:) = "https://github.com/login/oauth/authorize?client_id=test-client&state=#{state}&prompt=select_account"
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
    def revoke_authorization(_token)
      raise error if error
      self.revoke_calls = revoke_calls.to_i + 1
    end
    def user_installations(_token)
      return user_installations_result unless user_installations_result.nil?

      [ installation(123) ]
    end
    def repository_file(*)
      self.file_calls = file_calls.to_i + 1
      raise file_error if file_error
      raise Github::Client::NotFound, "not found" unless file_result

      file_result
    end
    def create_file(_installation, owner, name, path, content:, message:)
      raise file_error if file_error
      self.file_calls = file_calls.to_i + 1
      self.created_files = Array(created_files) << { owner: owner, name: name, path: path, content: content, message: message }
      { "content" => { "path" => path } }
    end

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

  test "user can start account-level GitHub App installation from profile with one-time state" do
    fake = FakeGithubClient.new
    with_github_client(fake) do
      post github_connection_url
    end

    assert_redirected_to %r{\Ahttps://github.com/login/oauth/authorize\?client_id=test-client&state=}
    assert_equal "select_account", Rack::Utils.parse_query(URI(response.location).query).fetch("prompt")
    assert_no_match(/project_id/, response.location)
  end

  test "existing GitHub App installation links automatically without opening installation settings" do
    fake = FakeGithubClient.new
    with_github_client(fake) do
      post github_connection_url
      state = Rack::Utils.parse_query(URI(response.location).query).fetch("state")
      assert_difference("GithubInstallation.count", 1) do
        get github_app_callback_url, params: { state: state, code: "code" }
      end
    end

    assert_redirected_to edit_user_registration_url(anchor: "github-connection")
    assert_equal "GitHub connected as alex-gh.", flash[:notice]
  end

  test "user without an installation continues automatically from authorization into installation" do
    fake = FakeGithubClient.new(user_installations_result: [])
    authorization_state = nil
    with_github_client(fake) do
      post github_connection_url
      authorization_state = Rack::Utils.parse_query(URI(response.location).query).fetch("state")
      get github_app_callback_url, params: { state: authorization_state, code: "code" }
    end

    assert_redirected_to %r{\Ahttps://github.com/apps/deliverabl-test/installations/new\?state=}
    installation_state = Rack::Utils.parse_query(URI(response.location).query).fetch("state")
    assert_not_equal authorization_state, installation_state
  end

  test "callback rejects invalid state without persisting an installation" do
    assert_no_difference("GithubInstallation.count") do
      get github_app_callback_url, params: { state: "forged", code: "code", installation_id: 123 }
    end
    assert_redirected_to edit_user_registration_url(anchor: "github-connection")
    assert_equal "The GitHub connection expired or could not be verified. Please try again.", flash[:alert]
  end

  test "successful callback associates reusable installation with account and returns to profile" do
    fake = FakeGithubClient.new
    with_github_client(fake) do
      post github_connection_url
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
    assert_redirected_to edit_user_registration_url(anchor: "github-connection")
    assert_equal "GitHub connected as alex-gh.", flash[:notice]
  end

  test "canceled authorization returns to recoverable setup" do
    fake = FakeGithubClient.new
    with_github_client(fake) do
      post github_connection_url
      state = Rack::Utils.parse_query(URI(response.location).query).fetch("state")
      get github_app_callback_url, params: { state: state, error: "access_denied" }
    end
    assert_redirected_to edit_user_registration_url(anchor: "github-connection")
    assert_match(/canceled/, flash[:alert])
  end

  test "denied required permissions do not persist a false connection" do
    denied = { "id" => 123, "account" => { "id" => 77, "login" => "alex-gh", "type" => "User" }, "repository_selection" => "all", "permissions" => { "contents" => "read" } }
    fake = FakeGithubClient.new(installation_result: denied)
    with_github_client(fake) do
      post github_connection_url
      state = Rack::Utils.parse_query(URI(response.location).query).fetch("state")
      assert_no_difference("GithubInstallation.count") do
        get github_app_callback_url, params: { state: state, code: "code", installation_id: 123 }
      end
    end
    assert_redirected_to edit_user_registration_url(anchor: "github-connection")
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

  test "requirements-first creation initializes a project-specific README without another AI call" do
    installation = create_installation
    attach_generated_requirements(@project, <<~MARKDOWN)
      ## Project overview

      Website Refresh helps local retailers launch accessible storefronts.

      ## Target users

      - Local retail teams

      ## Core requirements

      - Teams manage products and publish a storefront

      ## Constraints and considerations

      - Use Ruby on Rails and PostgreSQL
      - Deploy on Render

      ## Deferred / later

      - Native mobile applications
    MARKDOWN
    fake = FakeGithubClient.new

    with_github_client(fake) do
      assert_no_difference("AiGeneration.count") do
        post project_github_repository_url(@project), params: { github_installation_id: reference(installation), repository_name: "website-refresh" }
      end
    end

    repository = @project.reload.github_repository
    assert_predicate repository, :readme_ready?
    assert_equal 1, fake.created_files.size
    readme = fake.created_files.sole
    assert_equal "README.md", readme.fetch(:path)
    assert_equal "Initialize project README", readme.fetch(:message)
    assert_includes readme.fetch(:content), "# Website Refresh"
    assert_includes readme.fetch(:content), "accessible storefronts"
    assert_includes readme.fetch(:content), "Ruby on Rails and PostgreSQL"
    assert_includes readme.fetch(:content), "Render"
    assert_not_includes readme.fetch(:content), "Native mobile applications"
  end

  test "README failure preserves the association and can be retried safely" do
    installation = create_installation
    attach_generated_requirements(@project, "## Project overview\n\nA useful storefront application.")
    failure = Github::Client::Error.new("GitHub is unavailable right now. Please try again.")
    failed_client = FakeGithubClient.new(file_error: failure)

    with_github_client(failed_client) do
      assert_difference("GithubRepository.count", 1) do
        post project_github_repository_url(@project), params: { github_installation_id: reference(installation), repository_name: "website-refresh" }
      end
    end

    repository = @project.reload.github_repository
    assert_predicate repository, :readme_status_initialization_failed?
    assert_match(/repository is connected.*retry/i, flash[:alert])

    retry_client = FakeGithubClient.new
    with_github_client(retry_client) do
      post initialize_readme_project_github_repository_url(@project)
    end
    assert_predicate repository.reload, :readme_status_initialized?
    assert_equal 1, retry_client.created_files.size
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

    post initialize_readme_project_github_repository_url(@project)
    assert_response :not_found
  end

  test "revoked installation becomes recoverably disconnected" do
    installation = create_installation
    fake = FakeGithubClient.new(error: Github::Client::Unauthorized.new("GitHub access has expired or was revoked. Reconnect and try again."))
    with_github_client(fake) { get project_github_repository_url(@project) }
    assert_response :success
    assert_predicate installation.reload, :revoked_at?
    assert_select "a[href='#{edit_user_registration_path(anchor: "github-connection")}']", text: "Connect GitHub in profile"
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

  test "connected project shows GitHub username and direct repository link" do
    installation = create_installation
    @project.create_github_repository!(github_installation: installation, repository_id: 44, owner: "alex-gh", name: "website-refresh", html_url: "https://github.com/alex-gh/website-refresh", private: true)

    get project_github_repository_url(@project)
    assert_response :success
    assert_select "[data-testid='github-repository-connected']", text: /Connected to GitHub.*GitHub account:.*alex-gh.*website-refresh/m
    assert_select "a[href='https://github.com/alex-gh/website-refresh'][target='_blank']", text: "View on GitHub ↗"

    get project_url(@project)
    assert_response :success
    assert_select "[data-testid='builder-setup-card']", text: /GitHub connected.*GitHub account:.*alex-gh.*website-refresh.*Your code stays in your GitHub account/m
    assert_select "[data-testid='builder-setup-card'] a[href='https://github.com/alex-gh/website-refresh'][target='_blank']", text: "View on GitHub ↗"
  end

  test "profile owns GitHub connection status and project links there when disconnected" do
    get edit_user_registration_url
    assert_response :success
    assert_select "[data-testid='profile-github-connection']", text: /GitHub not connected.*Connect GitHub/m
    assert_select "form[action='#{github_connection_path}']"

    get project_url(@project)
    assert_response :success
    assert_select "[data-testid='builder-setup-card']", text: /GitHub not connected.*Connect GitHub in profile/m
    assert_select "[data-testid='builder-setup-card'] a[href='#{edit_user_registration_path(anchor: "github-connection")}']"
    assert_select "[data-testid='view-on-github']", count: 0
  end

  test "profile and project confirm reusable account connection before repository setup" do
    create_installation

    get edit_user_registration_url
    assert_response :success
    assert_select "[data-testid='profile-github-connection']", text: /Connected to GitHub.*alex-gh/m do
      assert_select "button[type='button'][data-action='dialog#open']", text: "Unlink GitHub"
      assert_select "dialog[data-dialog-target='dialog'][aria-labelledby]", text: /Unlink alex-gh\?.*repositories and code will remain in GitHub.*Keep connected.*Confirm unlink/m
      assert_select "form[action='#{github_connection_path}'][data-turbo-confirm]", count: 0
    end

    get project_url(@project)
    assert_response :success
    assert_select "[data-testid='builder-setup-card']", text: /GitHub connected.*alex-gh.*does not have a repository yet/m
    assert_select "[data-testid='builder-setup-card'] a[href='#{project_github_repository_path(@project)}']", text: "Set up repository →"
  end

  test "account owner can unlink and then relink GitHub without deleting repository records" do
    installation = create_installation
    @project.create_github_repository!(github_installation: installation, repository_id: 44, owner: "alex-gh", name: "website-refresh", html_url: "https://github.com/alex-gh/website-refresh", private: true)

    fake = FakeGithubClient.new
    with_github_client(fake) do
      assert_no_difference("GithubInstallation.count") do
        assert_no_difference("GithubRepository.count") do
          delete github_connection_url, params: { github_installation_id: reference(installation) }
        end
      end
    end

    assert_equal 1, fake.revoke_calls
    assert_predicate installation.reload, :revoked_at?
    assert_nil installation.user_access_token
    assert_redirected_to edit_user_registration_url(anchor: "github-connection")
    assert_match(/repositories and code remain in GitHub/, flash[:notice])

    get edit_user_registration_url
    assert_select "[data-testid='profile-github-connection']", text: /GitHub not connected.*Reconnect GitHub/m

    fake = FakeGithubClient.new
    with_github_client(fake) do
      post github_connection_url
      state = Rack::Utils.parse_query(URI(response.location).query).fetch("state")
      assert_no_difference("GithubInstallation.count") do
        get github_app_callback_url, params: { state: state, code: "code", installation_id: installation.installation_id }
      end
    end

    assert_predicate installation.reload, :active?
    assert_equal "github-user-secret", installation.user_access_token
  end

  test "user cannot unlink another account's GitHub installation" do
    other_installation = create_installation(user: users(:two), installation_id: 999, account_id: 888)

    delete github_connection_url, params: { github_installation_id: reference(other_installation) }

    assert_response :not_found
    assert_predicate other_installation.reload, :active?
  end

  test "unlinks locally even when the remote GitHub revocation call fails" do
    installation = create_installation
    fake = FakeGithubClient.new(error: Github::Client::Error.new("GitHub is unavailable right now. Please try again."))

    with_github_client(fake) do
      delete github_connection_url, params: { github_installation_id: reference(installation) }
    end

    assert_not_predicate installation.reload, :active?
    assert_redirected_to edit_user_registration_url(anchor: "github-connection")
    assert_match(/GitHub unlinked from Deliverabl/, flash[:notice])
  end

  private

  def create_installation(user: @user, installation_id: 123, account_id: 77)
    user.github_installations.create!(installation_id: installation_id, account_id: account_id, account_login: user == @user ? "alex-gh" : "jamie-gh", account_type: "User", repository_selection: "all", permissions: { "administration" => "write" }, user_access_token: "github-user-secret", refresh_token: "github-refresh-secret")
  end

  def reference(installation)
    installation.signed_id(purpose: :github_setup)
  end

  def attach_generated_requirements(project, document)
    project.resources.attach(io: StringIO.new(document), filename: "#{project.slug}-requirements.md", content_type: "text/markdown")
    project.resources.attachments.order(:created_at, :id).last.update!(resource_type: "requirements")
  end

  def with_github_client(fake)
    original_new = Github::Client.method(:new)
    Github::Client.define_singleton_method(:new) { |*| fake }
    yield
  ensure
    Github::Client.define_singleton_method(:new, original_new)
  end
end
