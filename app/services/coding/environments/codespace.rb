require "base64"
require "shellwords"

module Coding
  module Environments
    # Phase-1 concrete Coding::Environment: a GitHub Codespace for the customer's
    # own repo. Deliverabl's job process only ever acts as an API/SSH *client* here —
    # command execution happens on GitHub's infrastructure, never on the Deliverabl
    # host, which is the actual isolation boundary (not just a tmp directory).
    #
    # Requires the `gh` CLI to be available on the job runner for `run_command`
    # (there is no plain REST endpoint for Codespaces command execution — GitHub
    # only exposes that through SSH-over-`gh`). Live behavior is unverified against
    # the real GitHub API/gh CLI in this environment; see Pending inputs in the plan.
    class Codespace < Coding::Environment
      STATE_MAP = {
        "Available" => :ready,
        "Provisioning" => :provisioning,
        "Awaiting" => :provisioning,
        "Starting" => :provisioning,
        "Queued" => :provisioning,
        "Created" => :provisioning,
        "ShuttingDown" => :suspended,
        "Stopped" => :suspended,
        "Archived" => :suspended,
        "Unavailable" => :failed,
        "Deleted" => :terminated,
        "Failed" => :failed
      }.freeze

      def initialize(installation:, owner:, repo:, github_client: Github::Client.new, shell: Coding::ShellExecutor.new)
        @installation = installation
        @owner = owner
        @repo = repo
        @github_client = github_client
        @shell = shell
        @codespace_name = nil
      end

      attr_reader :codespace_name

      def create!(repo_full_name:, branch:)
        response = @github_client.create_codespace(@installation, @owner, @repo, branch: branch)
        @codespace_name = response.fetch("name")
      rescue Github::Client::Error => error
        raise Coding::ProvisioningError, "Could not create a build environment: #{error.message}"
      end

      def connect!(external_id)
        @codespace_name = external_id
      end

      def status
        raise Coding::WorkspaceError, "No codespace connected" unless @codespace_name

        response = @github_client.codespace(@installation, @codespace_name)
        STATE_MAP.fetch(response["state"], :provisioning)
      rescue Github::Client::NotFound
        :terminated
      rescue Github::Client::Error => error
        raise Coding::ProvisioningError, "Could not check build environment status: #{error.message}"
      end

      def read_file(path)
        result = run_command("cat #{shell_quote(path)}")
        result.stdout
      end

      def write_file(path, content)
        encoded = Base64.strict_encode64(content)
        run_command("mkdir -p $(dirname #{shell_quote(path)}) && echo #{shell_quote(encoded)} | base64 -d > #{shell_quote(path)}")
      end

      def search_code(query)
        result = run_command("grep -rn --exclude-dir=.git -- #{shell_quote(query)} .")
        result.stdout
      end

      def run_command(command, timeout: nil, redact: [])
        ensure_connected!
        result = @shell.call(
          "gh", "codespace", "ssh", "--codespace", @codespace_name, "--", command,
          env: { "GH_TOKEN" => @github_client.scoped_installation_token(@installation) },
          timeout: timeout || Coding::ShellExecutor::DEFAULT_TIMEOUT,
          redact: redact
        )
        unless result.success?
          raise Coding::CommandFailedError, "Command failed (exit #{result.exit_status}): #{scrub(result.stderr.presence || command, redact)}"
        end

        result
      end

      # The push URL necessarily embeds a live, repo-write GitHub token as plain
      # text (there is no remote-env-forwarding path over `gh codespace ssh` to
      # avoid this) — `redact:` keeps that token out of any exception message a
      # failed push would otherwise raise it in.
      def commit_and_push!(message:, installation_token:, branch:)
        push_url = "https://x-access-token:#{installation_token}@github.com/#{@owner}/#{@repo}.git"
        run_command(<<~SHELL.squish, redact: [ installation_token ])
          git add -A &&
          (git diff --cached --quiet || git commit -m #{shell_quote(message)}) &&
          git push #{shell_quote(push_url)} HEAD:#{shell_quote(branch)}
        SHELL
      end

      def suspend!
        return unless @codespace_name

        @github_client.stop_codespace(@installation, @codespace_name)
      rescue Github::Client::NotFound
        nil
      end

      def destroy!
        return unless @codespace_name

        @github_client.delete_codespace(@installation, @codespace_name)
      rescue Github::Client::NotFound
        nil
      end

      private

      def ensure_connected!
        raise Coding::WorkspaceError, "No codespace connected — call #create! or #connect! first" unless @codespace_name
      end

      def shell_quote(value)
        Shellwords.escape(value.to_s)
      end

      def scrub(text, secrets)
        secrets.compact.reduce(text.to_s) { |scrubbed, secret| scrubbed.gsub(secret, "[REDACTED]") }
      end
    end
  end
end
