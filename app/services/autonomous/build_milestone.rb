module Autonomous
  # Assembles the implementation prompt for one milestone — the existing
  # Ai::GenerateMilestoneImplementationPrompt is called completely unchanged — then
  # prepends the mandatory Efficient Usage and Design Quality instructions plus the
  # benchmark brief, and hands the whole thing to Coding::ExecuteMilestone.
  class BuildMilestone
    def initialize(build:, milestone:, workspace:, extra_context: nil, ai_client: Rails.application.config.x.ai.client_factory.call, coding_client: Rails.application.config.x.coding.client_factory.call)
      @build = build
      @milestone = milestone
      @workspace = workspace
      @extra_context = extra_context
      @ai_client = ai_client
      @coding_client = coding_client
    end

    def call
      project = @build.project
      prompt = [
        Coding::Instructions::EFFICIENT_USAGE,
        Coding::Instructions::DESIGN_QUALITY,
        @build.benchmark_brief&.to_prompt_fragment,
        base_prompt(project),
        @extra_context
      ].compact_blank.join("\n\n---\n\n")

      Coding::ExecuteMilestone.new(
        project: project,
        user: project.creator,
        milestone: @milestone,
        build_environment: @build.build_environment,
        workspace: @workspace,
        prompt: prompt,
        client: @coding_client
      ).call
    end

    private

    def base_prompt(project)
      Ai::GenerateMilestoneImplementationPrompt.new(project: project, milestone: @milestone, user: project.creator, client: @ai_client).call.fetch("prompt")
    end
  end
end
