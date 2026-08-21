module Autonomous
  # Runs once per autonomous build, inside the isolated environment: clones the
  # Rails starter template, drops its git history, and makes it the first commit
  # on the customer's own (currently empty) repo/branch — before any requirements,
  # roadmap, or coding work begins.
  #
  # Assumes the environment's checkout already lives under /workspaces/<something>
  # (the GitHub Codespaces convention for a repo-backed codespace); locates it
  # defensively rather than hardcoding a name. Unverified against a real Codespace —
  # see Pending inputs in the plan.
  class SeedStarterTemplate
    def initialize(environment:, template_repo: Rails.application.config.x.coding.starter_template_repo)
      @environment = environment
      @template_repo = template_repo
    end

    # Copies the starter template's files into the environment's already-cloned
    # customer repo (created empty via the GitHub API, so its .git/remote is left
    # untouched here) and makes the first commit. Does not push — the caller pushes
    # using a freshly-minted installation token via Environment#commit_and_push!.
    def call
      @environment.run_command(<<~SHELL.squish)
        set -e &&
        REPO_DIR="$(find /workspaces -mindepth 1 -maxdepth 1 -type d | head -1)" &&
        cd "$REPO_DIR" &&
        rm -rf /tmp/deliverabl_starter &&
        git clone --depth 1 #{shell_quote(@template_repo)} /tmp/deliverabl_starter &&
        rm -rf /tmp/deliverabl_starter/.git &&
        shopt -s dotglob &&
        cp -r /tmp/deliverabl_starter/* . &&
        rm -rf /tmp/deliverabl_starter &&
        git config user.email "build@deliverabl.io" &&
        git config user.name "Deliverabl" &&
        git add -A &&
        git commit -m "Initial commit from Rails starter template"
      SHELL
    end

    private

    def shell_quote(value)
      Shellwords.escape(value.to_s)
    end
  end
end
