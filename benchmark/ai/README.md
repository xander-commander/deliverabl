# Project-plan model benchmark

This benchmark sends the same five inputs and strict project-plan schema once to
`gpt-5-mini` and once to `gpt-4.1-mini` (10 paid Responses API calls total).
The SignalNest case is reconstructed because its original requirements text is
not present in this repository; replace that entry before running if the exact
sample is available.

Run only with an API key whose OpenAI project spending controls are configured:

```sh
CONFIRM_PAID_OPENAI_BENCHMARK=yes bin/rails ai:benchmark:project_plans
```

Results are written under `tmp/` as JSONL. Each record includes latency, token
usage, estimated cost, success, milestone and item counts, strict structural
validation, request/response IDs, and the generated plan for local quality
review. The task makes no database records and cannot exceed the fixed 10-call
matrix without a code change.

Review each paired output on a 0–2 scale for each criterion (0 = unacceptable,
1 = minor edits needed, 2 = strong):

- meaningful outcome/capability milestones;
- approximately 5–8 milestones when appropriate;
- intelligent grouping of related requirements;
- cross-cutting concerns folded into relevant work;
- actionable milestone items, typically around 3–6 per milestone;
- no unsupported implementation details;
- no important omissions;
- no obvious duplicates;
- easy to review and edit.

Do not switch production models unless `gpt-4.1-mini` has materially lower median
latency, reliable structured validation, and no meaningful quality regression
across the paired review.
