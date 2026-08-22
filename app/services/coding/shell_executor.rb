require "open3"
require "timeout"

module Coding
  # Thin wrapper around actually running a command, isolated behind an interface so
  # Coding::Environments::Codespace can be tested with a fake executor that never
  # touches a real shell/gh CLI/GitHub Codespace.
  class ShellExecutor
    DEFAULT_TIMEOUT = 10.minutes

    Result = Data.define(:stdout, :stderr, :exit_status) do
      def success? = exit_status.zero?
    end

    def call(*command, env: {}, timeout: DEFAULT_TIMEOUT, redact: [])
      stdout_str = nil
      stderr_str = nil
      exit_status = nil
      popen_args = env.present? ? [ env, *command ] : command

      Open3.popen3(*popen_args) do |stdin, stdout, stderr, wait_thr|
        stdin.close
        begin
          Timeout.timeout(timeout) do
            stdout_str = stdout.read
            stderr_str = stderr.read
            exit_status = wait_thr.value.exitstatus
          end
        rescue Timeout::Error
          kill_process_tree(wait_thr.pid)
          raise Coding::CommandFailedError, "Command timed out after #{timeout} seconds: #{scrub(command.join(' '), redact)}"
        end
      end

      Result.new(stdout: stdout_str, stderr: stderr_str, exit_status: exit_status)
    end

    private

    def scrub(text, secrets)
      secrets.compact.reduce(text.to_s) { |scrubbed, secret| scrubbed.gsub(secret, "[REDACTED]") }
    end

    def kill_process_tree(pid)
      Process.kill("TERM", pid)
      Process.wait(pid, Process::WNOHANG)
    rescue Errno::ESRCH, Errno::ECHILD
      nil
    ensure
      begin
        Process.kill("KILL", pid)
      rescue Errno::ESRCH
        nil
      end
    end
  end
end
