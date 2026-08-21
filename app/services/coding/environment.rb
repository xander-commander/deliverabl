module Coding
  # Abstract interface for an isolated, disposable build environment. Customer
  # project code executes only through an implementation of this interface —
  # never on the Deliverabl/Solid Queue host. The first concrete implementation is
  # Coding::Environments::Codespace; the interface exists so that could be swapped
  # for a different backend (container/VM) later without touching callers.
  class Environment
    # Creates the environment for the given repo/branch. Returns immediately —
    # provisioning is asynchronous; callers poll #status until #ready?.
    def create!(repo_full_name:, branch:)
      raise NotImplementedError
    end

    # Reconnects to a previously-provisioned environment (external_id from a
    # persisted BuildEnvironment) rather than creating a new one.
    def connect!(external_id)
      raise NotImplementedError
    end

    def status
      raise NotImplementedError
    end

    def ready?
      status == :ready
    end

    def read_file(path)
      raise NotImplementedError
    end

    def write_file(path, content)
      raise NotImplementedError
    end

    def run_command(command, timeout: nil)
      raise NotImplementedError
    end

    def search_code(query)
      raise NotImplementedError
    end

    # Commits and pushes using a short-lived, repo-scoped token obtained fresh
    # from Github::Client immediately before the push — never a durable credential.
    def commit_and_push!(message:, installation_token:, branch:)
      raise NotImplementedError
    end

    def suspend!
      raise NotImplementedError
    end

    def destroy!
      raise NotImplementedError
    end
  end
end
