require "test_helper"

class Autonomous::PublishDockerImageTest < ActiveSupport::TestCase
  FakeWorkspace = Struct.new(:commands, :revision) do
    def run_command(command)
      self.commands ||= []
      commands << command
      stdout = command.start_with?("git rev-parse") ? "#{revision}\n" : ""
      Coding::ShellExecutor::Result.new(stdout: stdout, stderr: "", exit_status: 0)
    end
  end

  FakeConfig = Struct.new(:host, :namespace, :username, :token, keyword_init: true)

  def config
    FakeConfig.new(host: "ghcr.io", namespace: "deliverabl", username: "deliverabl-bot", token: "ghp_secret")
  end

  test "builds and pushes an image tagged with the current commit sha" do
    project = projects(:public_website)
    workspace = FakeWorkspace.new(revision: "abc1234")

    image_ref = Autonomous::PublishDockerImage.new(project: project, workspace: workspace, config: config).call

    assert_equal "ghcr.io/deliverabl/deliverabl-project-#{project.id}:abc1234", image_ref
    build_command = workspace.commands.find { |c| c.include?("docker build") }
    assert_includes build_command, "docker build -t ghcr.io/deliverabl/deliverabl-project-#{project.id}:abc1234 ."
    assert_includes build_command, "docker push ghcr.io/deliverabl/deliverabl-project-#{project.id}:abc1234"
    assert_includes build_command, "ghp_secret"
  end

  test "raises a ConfigurationError instead of silently building without a registry configured" do
    project = projects(:public_website)
    workspace = FakeWorkspace.new(revision: "abc1234")
    incomplete_config = FakeConfig.new(host: "ghcr.io", namespace: nil, username: "bot", token: "token")

    assert_raises(Hosting::ConfigurationError) do
      Autonomous::PublishDockerImage.new(project: project, workspace: workspace, config: incomplete_config).call
    end
    assert_nil workspace.commands
  end
end
