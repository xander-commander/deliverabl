require "test_helper"

class Coding::Environments::CodespaceTest < ActiveSupport::TestCase
  FakeGithubClient = Struct.new(:codespace_state, :calls, :token) do
    def create_codespace(_installation, _owner, _repo, branch:)
      self.calls ||= []
      calls << [ :create_codespace, branch ]
      { "name" => "fancy-space-12345" }
    end

    def codespace(_installation, name)
      self.calls ||= []
      calls << [ :codespace, name ]
      { "state" => codespace_state }
    end

    def stop_codespace(_installation, name)
      self.calls ||= []
      calls << [ :stop_codespace, name ]
      {}
    end

    def delete_codespace(_installation, name)
      self.calls ||= []
      calls << [ :delete_codespace, name ]
      {}
    end

    def scoped_installation_token(_installation)
      token || "ghs_faketoken"
    end
  end

  FakeShell = Struct.new(:results, :calls) do
    def call(*command, env: {}, timeout: nil, redact: [])
      self.calls ||= []
      calls << { command: command, env: env, redact: redact }
      Coding::ShellExecutor::Result.new(stdout: (results || {}).fetch(:stdout, ""), stderr: (results || {}).fetch(:stderr, ""), exit_status: (results || {}).fetch(:exit_status, 0))
    end
  end

  def installation
    @installation ||= users(:one).github_installations.create!(
      installation_id: 123, account_id: 77, account_login: "alex-gh", account_type: "User", repository_selection: "all", permissions: {}
    )
  end

  def build_environment(github_client:, shell:)
    Coding::Environments::Codespace.new(installation: installation, owner: "alex-gh", repo: "demo-app", github_client: github_client, shell: shell)
  end

  test "create! stores the codespace name returned by the API" do
    github_client = FakeGithubClient.new
    environment = build_environment(github_client: github_client, shell: FakeShell.new)

    environment.create!(repo_full_name: "alex-gh/demo-app", branch: "main")

    assert_equal "fancy-space-12345", environment.codespace_name
    assert_includes github_client.calls, [ :create_codespace, "main" ]
  end

  test "status maps the GitHub API state to a normalized symbol" do
    github_client = FakeGithubClient.new("Available")
    environment = build_environment(github_client: github_client, shell: FakeShell.new)
    environment.connect!("fancy-space-12345")

    assert_equal :ready, environment.status

    github_client.codespace_state = "Provisioning"
    assert_equal :provisioning, environment.status
  end

  test "run_command shells out over gh codespace ssh with a fresh token and raises on failure" do
    shell = FakeShell.new({ stdout: "ok\n", exit_status: 0 })
    github_client = FakeGithubClient.new(nil, nil, "ghs_specific_token")
    environment = build_environment(github_client: github_client, shell: shell)
    environment.connect!("fancy-space-12345")

    result = environment.run_command("echo hi")

    assert_equal "ok\n", result.stdout
    call = shell.calls.first
    assert_equal [ "gh", "codespace", "ssh", "--codespace", "fancy-space-12345", "--", "echo hi" ], call[:command]
    assert_equal "ghs_specific_token", call[:env]["GH_TOKEN"]
  end

  test "run_command raises Coding::CommandFailedError on a nonzero exit" do
    shell = FakeShell.new({ stderr: "boom", exit_status: 1 })
    environment = build_environment(github_client: FakeGithubClient.new, shell: shell)
    environment.connect!("fancy-space-12345")

    assert_raises(Coding::CommandFailedError) { environment.run_command("false") }
  end

  test "run_command requires a connected codespace" do
    environment = build_environment(github_client: FakeGithubClient.new, shell: FakeShell.new)

    assert_raises(Coding::WorkspaceError) { environment.run_command("echo hi") }
  end

  test "commit_and_push! pushes to the customer repo using the supplied installation token" do
    shell = FakeShell.new
    environment = build_environment(github_client: FakeGithubClient.new, shell: shell)
    environment.connect!("fancy-space-12345")

    environment.commit_and_push!(message: "Initial commit", installation_token: "ghs_push_token", branch: "main")

    pushed_command = shell.calls.first[:command].last
    assert_includes pushed_command, "ghs_push_token@github.com/alex-gh/demo-app.git"
    assert_includes pushed_command, "HEAD:main"
  end

  test "commit_and_push! never leaks the installation token into a failure's error message" do
    shell = FakeShell.new({ stderr: "", exit_status: 1 })
    environment = build_environment(github_client: FakeGithubClient.new, shell: shell)
    environment.connect!("fancy-space-12345")

    error = assert_raises(Coding::CommandFailedError) do
      environment.commit_and_push!(message: "Initial commit", installation_token: "ghs_push_token", branch: "main")
    end

    assert_not_includes error.message, "ghs_push_token"
    assert_includes error.message, "[REDACTED]"
  end

  test "suspend! and destroy! are no-ops without a connected codespace" do
    environment = build_environment(github_client: FakeGithubClient.new, shell: FakeShell.new)

    assert_nothing_raised do
      environment.suspend!
      environment.destroy!
    end
  end
end
