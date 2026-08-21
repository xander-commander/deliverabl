require "test_helper"

class Coding::ShellExecutorTest < ActiveSupport::TestCase
  test "captures stdout, stderr, and exit status of a real command" do
    result = Coding::ShellExecutor.new.call("sh", "-c", "echo out; echo err 1>&2; exit 3")

    assert_equal "out\n", result.stdout
    assert_equal "err\n", result.stderr
    assert_equal 3, result.exit_status
    assert_not result.success?
  end

  test "success? is true for a zero exit status" do
    result = Coding::ShellExecutor.new.call("true")

    assert result.success?
  end

  test "raises Coding::CommandFailedError when the command exceeds the timeout" do
    assert_raises(Coding::CommandFailedError) do
      Coding::ShellExecutor.new.call("sleep", "5", timeout: 0.1)
    end
  end

  test "passes environment variables through to the command" do
    result = Coding::ShellExecutor.new.call("sh", "-c", "echo $MY_VAR", env: { "MY_VAR" => "hello" })

    assert_equal "hello\n", result.stdout
  end
end
