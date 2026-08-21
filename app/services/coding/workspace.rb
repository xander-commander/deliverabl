module Coding
  # Thin facade the coding-agent tool loop (Coding::ClaudeClient, not yet built)
  # calls into. Delegates every operation to the underlying Coding::Environment —
  # this class exists so tool implementations have one stable interface regardless
  # of which environment backend is behind it.
  class Workspace
    def initialize(environment)
      @environment = environment
    end

    delegate :read_file, :write_file, :run_command, :search_code, :commit_and_push!, to: :@environment
  end
end
