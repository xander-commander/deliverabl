require "test_helper"

class Autonomous::SeedStarterTemplateTest < ActiveSupport::TestCase
  FakeEnvironment = Struct.new(:commands) do
    def run_command(command)
      self.commands ||= []
      commands << command
      Coding::ShellExecutor::Result.new(stdout: "", stderr: "", exit_status: 0)
    end
  end

  test "clones the configured starter template and commits it without pushing" do
    environment = FakeEnvironment.new
    original = Rails.application.config.x.coding.starter_template_repo
    Rails.application.config.x.coding.starter_template_repo = "git@github.com:acme/starter.git"

    Autonomous::SeedStarterTemplate.new(environment: environment).call

    command = environment.commands.first
    assert_includes command, "git clone --depth 1 git@github.com:acme/starter.git"
    assert_includes command, "git commit -m"
    assert_not_includes command, "git push"
  ensure
    Rails.application.config.x.coding.starter_template_repo = original
  end

  test "accepts an explicit template repo instead of the configured default" do
    environment = FakeEnvironment.new

    Autonomous::SeedStarterTemplate.new(environment: environment, template_repo: "git@github.com:other/repo.git").call

    assert_includes environment.commands.first, "git@github.com:other/repo.git"
  end
end
