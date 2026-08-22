require "test_helper"

class AutonomousProjectsControllerTest < ActionDispatch::IntegrationTest
  FakeGithubClient = Struct.new(:error, :taken_once, :create_calls) do
    def create_repository(installation, name)
      self.create_calls = create_calls.to_i + 1
      if taken_once && create_calls == 1
        raise Github::Client::RepositoryNameTaken, "That repository name is already in use. Try another name."
      end
      raise error if error

      { "id" => 991, "name" => name, "owner" => { "login" => installation.account_login }, "html_url" => "https://github.com/#{installation.account_login}/#{name}", "default_branch" => "main", "private" => true }
    end
  end

  setup do
    @user = users(:one)
    sign_in @user
  end

  test "requires a connected GitHub account before starting" do
    get new_autonomous_project_url

    assert_redirected_to edit_user_registration_url(anchor: "github-connection")
  end

  test "creates the project and its private repository, then sends the creator into the requirements questionnaire" do
    installation = @user.github_installations.create!(installation_id: 1, account_id: 1, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {})
    fake = FakeGithubClient.new

    assert_difference [ "Project.count", "GithubRepository.count" ], 1 do
      with_github_client(fake) do
        post autonomous_project_url, params: { project: { name: "Syllabus Feedback" } }
      end
    end

    project = @user.projects.last
    assert project.autonomous_build_enabled?
    assert_equal "alex-gh", project.github_repository.owner
    assert_equal installation, project.github_repository.github_installation
    assert_redirected_to new_project_project_requirements_url(project)
  end

  test "retries once with a suffix when the suggested repository name is already taken" do
    @user.github_installations.create!(installation_id: 1, account_id: 1, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {})
    fake = FakeGithubClient.new(taken_once: true)

    with_github_client(fake) do
      post autonomous_project_url, params: { project: { name: "Syllabus Feedback" } }
    end

    assert_equal 2, fake.create_calls
    assert_redirected_to new_project_project_requirements_url(@user.projects.last)
  end

  test "destroys the project and shows an alert when GitHub repository creation fails" do
    @user.github_installations.create!(installation_id: 1, account_id: 1, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {})
    fake = FakeGithubClient.new(error: Github::Client::Error.new("GitHub is unavailable right now."))

    assert_no_difference "Project.count" do
      with_github_client(fake) do
        post autonomous_project_url, params: { project: { name: "Syllabus Feedback" } }
      end
    end

    assert_redirected_to new_autonomous_project_url
    assert_equal "We couldn't set up your project's repository: GitHub is unavailable right now.", flash[:alert]
  end

  test "a blank name re-renders the form without contacting GitHub" do
    @user.github_installations.create!(installation_id: 1, account_id: 1, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {})

    assert_no_difference "Project.count" do
      post autonomous_project_url, params: { project: { name: "" } }
    end

    assert_response :unprocessable_content
  end

  private

  def with_github_client(fake)
    original_new = Github::Client.method(:new)
    Github::Client.define_singleton_method(:new) { |*| fake }
    yield
  ensure
    Github::Client.define_singleton_method(:new, original_new)
  end
end
