# Project-plan model benchmark

This benchmark sends one representative input and the strict project-plan schema
to the centrally configured production planning model. SignalNest is the default;
the corpus also retains a professor syllabus planner and a genuinely small control
project for explicitly selected regression checks.
The SignalNest case is reconstructed because its original requirements text is
not present in this repository; replace that entry before running if the exact
sample is available.

Run only with an API key whose OpenAI project spending controls are configured:

```sh
CONFIRM_PAID_OPENAI_BENCHMARK=yes bin/rails ai:benchmark:project_plans
```

Select a different single fixture with `AI_BENCHMARK_SAMPLE=fixture_id`. Each
invocation makes exactly one paid request; it never runs the entire corpus.

Results are written under `tmp/` as JSONL. Each record includes latency, token
usage, estimated cost, success, milestone and item counts, strict structural
validation, request/response IDs, and the generated plan for local quality
review. The task makes no database records and cannot exceed the fixed corpus
without a code change.

Review each output on a 0–2 scale for each criterion (0 = unacceptable,
1 = minor edits needed, 2 = strong):

- meaningful outcome/capability milestones;
- a complete, ordered build path rather than source-summary grouping;
- depth proportional to the project, with the small control kept small;
- necessary implied functional work that makes confirmed scope work end to end;
- cross-cutting concerns folded into relevant work;
- meaningful, independently completable items above issue-ticket granularity;
- no unsupported implementation details;
- no important omissions;
- no obvious duplicates;
- a positive realization test: completing the plan would make the project real.

Production AI calls use the single centrally configured GPT-5.6 Terra model and
default to Low reasoning. Medium exceeded the production latency target in the
SignalNest roadmap verification. High is rejected and must never be benchmarked
or used as a fallback.

Record model, reasoning effort, latency, tokens, structured validation, milestone
count, item count, and the qualitative rubric for every run.
