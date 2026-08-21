module Autonomous
  # Re-invokes the same coding agent with the specific verification failures
  # appended as context, bounded by the caller's own retry budget (Autonomous::Phases::
  # VerifyingStep's RETRY_LIMITS entry) — this class does not loop itself.
  class RepairMilestone
    def initialize(build:, milestone:, workspace:, failing_items:, automated:)
      @build = build
      @milestone = milestone
      @workspace = workspace
      @failing_items = failing_items
      @automated = automated
    end

    def call
      Autonomous::BuildMilestone.new(build: @build, milestone: @milestone, workspace: @workspace, extra_context: failure_context).call
    end

    private

    def failure_context
      lines = [ "The previous attempt at this milestone did not pass verification. Fix the following before finishing:" ]
      unless @automated[:passed]
        lines << "- Automated tests failed (exit status #{@automated[:exit_status].inspect}):"
        lines << @automated[:stderr].presence || @automated[:stdout].presence || "(no output captured)"
      end
      @failing_items.each { |item| lines << "- Item not satisfied: #{item['reasoning']}" }
      lines.join("\n")
    end
  end
end
