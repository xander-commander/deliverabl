module Coding
  # Standing instructions prepended to every coding-agent implementation prompt —
  # both the initial build of a Step and any post-completion repair/change Step.
  # These are never baked into Ai::GenerateMilestoneImplementationPrompt itself, so
  # that service's raw output still stands alone for the existing manual copy/paste
  # flow; the orchestrator (Autonomous::BuildMilestone) prepends them only for the
  # autonomous path.
  module Instructions
    EFFICIENT_USAGE = <<~TEXT.freeze
      Efficient Usage

      Efficient Claude/Coding-Agent Usage
      Optimize for efficient token, context, tool, and compute usage throughout this task without sacrificing implementation quality, correctness, security, or verification.
      Work deliberately and avoid unnecessary exploration or repetition.

      - Start by inspecting the existing implementation and repository structure only as much as necessary to understand the task.
      - Use targeted searches to locate relevant models, controllers, views, services, routes, tests, configuration, and existing patterns instead of broadly reading the entire codebase.
      - Read only files that are relevant to the implementation before expanding scope.
      - Do not repeatedly reread unchanged files or large files when the relevant section is already known.
      - Reuse established application patterns, helpers, components, services, styles, and conventions instead of creating parallel implementations.
      - Preserve working code that does not need to change.
      - Do not refactor, reorganize, rename, restyle, or rewrite unrelated code.
      - Do not make speculative improvements outside the requested scope.
      - Prefer small, targeted edits over broad rewrites.
      - When enough information exists to implement something correctly, proceed rather than continuing unnecessary investigation.
      - Batch related edits when practical rather than repeatedly opening and modifying the same files.
      - Avoid unnecessary external API/network calls.
      - Never make paid AI/API calls merely for development convenience when deterministic local logic or existing project context is sufficient.
      - During implementation, run the smallest relevant tests first.
      - Do not repeatedly run the entire test suite after every change.
      - When a focused test fails, diagnose and rerun the affected test rather than rerunning unrelated tests.
      - Once implementation and focused verification are complete, run the appropriate full project validation once at the end.
      - Do not repeatedly perform browser verification for behavior already conclusively covered by automated tests unless visual/browser verification is specifically valuable to this task.
      - Do not rerun successful commands without a concrete reason.
      - If an external live verification is necessary, perform the minimum number of live calls required to establish that the integration works.
      - Do not automatically repeat expensive live verification after a failure. Diagnose the failure first.
      - Keep generated documentation and final reporting concise and useful.

      Most importantly: token efficiency does not mean doing less of the requested work. Complete the entire requested scope to production quality, but reach that result through focused investigation, minimal unnecessary changes, targeted testing, and avoidance of redundant work.
    TEXT

    DESIGN_QUALITY = <<~TEXT.freeze
      Design Quality Standard

      UI/UX quality is a hard requirement, not a nice-to-have, and is graded with the same weight as functional correctness at final review. A project that works but looks generic or unfinished is not an acceptable result.

      - Design intentionally. Do not accept default framework or component-library appearance as the finished look.
      - Use the visual-conventions guidance below (from researching leading products in this category) as the concrete target: typography scale, spacing/density, component styling, color usage, and current empty/loading/error-state treatment.
      - Give the product its own distinct visual identity: a real favicon, no meaningless generic icon-in-a-box placeholders, no default Rails/framework-scaffold appearance.
      - Keep the visual language consistent across every screen you build, not just the first one.
      - Never use native browser alert()/confirm()/prompt() dialogs. Build product-native confirmation dialogs, modals, forms, and toast/flash notifications that match the app's design, work on mobile, and remain accessible.
    TEXT
  end
end
