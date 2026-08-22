module Coding
  # Drives one Claude Sonnet coding session for a single milestone against an
  # already-provisioned, already-connected Coding::Workspace. Reports into the
  # existing AiGeneration ledger (feature: coding_milestone_execution) exactly like
  # every other Ai:: service, and records the tool-call transcript into a
  # CodingAgentRun (the ledger row itself is deliberately kept lightweight).
  #
  # Does not commit or push — that stays the orchestrator's decision, made only
  # after whatever verification exists for this milestone.
  class ExecuteMilestone < Ai::Generation
    SYSTEM_PROMPT = <<~TEXT.freeze
      You are an autonomous coding agent working inside an isolated development
      environment on a real customer application. Use the provided tools to inspect,
      edit, and verify the codebase. Work only within the repository. When the
      requested work is complete, stop and briefly summarize what you changed.
    TEXT

    TOOLS = [
      {
        name: "read_file",
        description: "Read the full contents of a file, path relative to the repository root.",
        input_schema: { type: "object", properties: { path: { type: "string" } }, required: [ "path" ] }
      },
      {
        name: "write_file",
        description: "Write (create or overwrite) a file's full contents, path relative to the repository root.",
        input_schema: { type: "object", properties: { path: { type: "string" }, content: { type: "string" } }, required: [ "path", "content" ] }
      },
      {
        name: "run_command",
        description: "Run a shell command in the repository root (e.g. tests, linters, migrations) and return its output.",
        input_schema: { type: "object", properties: { command: { type: "string" } }, required: [ "command" ] }
      },
      {
        name: "search_code",
        description: "Search the repository for a text pattern, like grep, and return matching lines.",
        input_schema: { type: "object", properties: { query: { type: "string" } }, required: [ "query" ] }
      }
    ].freeze

    def initialize(project:, user:, milestone:, build_environment:, workspace:, prompt:, client: ClaudeClient.new)
      @project = project
      @user = user
      @milestone = milestone
      @build_environment = build_environment
      @workspace = workspace
      @prompt = prompt
      @client = client
      @files_changed = []
    end

    def call
      generation = Ai::Quota.reserve!(project: project, user: user, feature: :coding_milestone_execution)
      run = CodingAgentRun.create!(milestone: @milestone, build_environment: @build_environment, ai_generation: generation, status: :in_progress)

      data = with_quota(:coding_milestone_execution, generation: generation, provider: "anthropic") do
        result = @client.run(system: SYSTEM_PROMPT, prompt: @prompt, tools: TOOLS, tool_executor: method(:execute_tool))
        client_result = Ai::Client::Result.new(
          data: {}, response_id: result.request_id, request_id: result.request_id,
          model: result.model, usage: result.usage, elapsed_ms: result.elapsed_ms
        )
        [ { final_text: result.final_text, files_changed: @files_changed.uniq, transcript: result.transcript }, client_result ]
      end

      run.update!(status: :succeeded, transcript: data[:transcript], files_changed: data[:files_changed])
      data.slice(:final_text, :files_changed).merge(coding_agent_run_id: run.id)
    rescue Coding::Error => error
      run&.update!(status: :failed)
      generation&.update!(status: :failed, error_code: error.class.name.demodulize.underscore, completed_at: Time.current)
      raise
    end

    private

    attr_reader :project, :user

    def execute_tool(name, input)
      case name
      when "read_file" then @workspace.read_file(input["path"])
      when "write_file"
        @workspace.write_file(input["path"], input["content"])
        @files_changed << input["path"]
        "Wrote #{input['path']}"
      when "run_command"
        result = @workspace.run_command(input["command"])
        "exit_status: #{result.exit_status}\nstdout:\n#{result.stdout}\nstderr:\n#{result.stderr}"
      when "search_code" then @workspace.search_code(input["query"])
      else
        "Error: unknown tool #{name}"
      end
    rescue Coding::CommandFailedError => error
      "Error: #{error.message}"
    end
  end
end
