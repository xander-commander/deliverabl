# SignalNest MVP production-flow verification — Terra Low — 2026-08-16

## Verdict

GPT-5.6 Terra with Low reasoning completed the one-call maintained-roadmap
generation in 27.340 seconds, under Deliverabl's 30-second hard timeout.
However, the returned roadmap is materially below the MVP quality bar. It
contains two identical, malformed billing items made from exclusions and launch
criteria, has weak outcome grouping in several places, and does not clearly
represent every required end-to-end behavior. Terra Low therefore passes the
latency requirement but is not a viable single MVP configuration on this run.

The Medium run returned no roadmap, so a direct roadmap-to-roadmap quality
comparison is unavailable. No prompt, schema, reconciliation, context, or UI
changes were made to compensate for the Low result, and no retry or alternate
model was run.

## Configuration and flow

- Configured and returned model: `gpt-5.6-terra`
- Reasoning effort: `low`
- Request timeout: 30 seconds
- Requirements calls: 1
- Requirements finalization calls: 0
- Maintained-roadmap calls: 1
- Roadmap generation shape: one call

The normal flow generated requirements from the SignalNest questionnaire,
returned four material decisions, saved the generated requirements, and then
generated the maintained roadmap from the saved requirements, the existing
requirements PDF, Jira CSV, dashboard image, and saved project note. Decisions
were not answered or invented, so the finalization call was not used.

## Live telemetry

Terra pricing used for the estimates is $2.00 per million input tokens and
$12.00 per million output tokens.

| Major user action | Returned model | Latency | Input tokens | Output tokens | Reasoning tokens | Total tokens | Estimated cost |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Requirements generation | `gpt-5.6-terra` | 10.810s | 1,017 | 1,035 | 80 | 2,052 | $0.014454 |
| Requirements finalization | N/A | N/A | N/A | N/A | N/A | N/A | $0 |
| Maintained roadmap generation | `gpt-5.6-terra` | 27.340s | 10,135 | 3,434 | 617 | 13,569 | $0.061478 |

The roadmap completed 2.660 seconds inside the hard limit. Total estimated cost
for the two-call end-to-end verification was $0.075932.

## Roadmap result

- Milestones: 8
- Milestone items: 47
- Completed under 30 seconds: yes
- Deferred items: 3
- Unclassified items: 0

The complete normalized roadmap returned by Deliverabl follows. Checked items
were marked complete from authoritative Jira state; unchecked items were not.

### 1. Secure account and workspace access

- [x] Add password reset flow
- [x] Build email and password authentication
- [ ] Add email verification
- [ ] Resend pending invitations
- [ ] Fix expired invitation refresh behavior
- [ ] Allow workspace owners to remove members
- [ ] Invite workspace members

### 2. Capture and manage customer feedback

- [x] Create manual feedback entry form
- [x] Add tags to feedback
- [ ] Reset feedback filters reliably
- [ ] Edit feedback entries with permitted access

### 3. Customer context becomes actionable insight

- [ ] Create customer profiles
- [ ] Show customer feedback history
- [ ] Show last feedback date on customer profile
- [ ] Add useful empty states
- [ ] Merge duplicate customer profiles
- [ ] Show customer-associated themes
- [ ] Create feedback themes
- [ ] Manage theme lifecycle status

### 4. Teams can join and coordinate in a workspace

- [ ] Create a workspace during onboarding
- [ ] Allow workspace rename
- [ ] Show unread mention badge
- [ ] Support @mentions in comments

### 5. Feedback can be found and managed confidently

- [ ] Search feedback
- [ ] Filter feedback by status and tags
- [ ] Add feedback deletion confirmation
- [ ] Support rich text formatting in feedback

### 6. Teams can review recurring product needs

- [ ] Add mark all notifications read
- [ ] Show feedback count per theme
- [ ] Sort themes by activity
- [ ] Build lightweight insights overview
- [ ] Copy customer email from profile

### 7. Customers can subscribe and manage billing

- [ ] Add subscription checkout
- [ ] Display subscription status
- [ ] Refresh billing state after cancellation
- [ ] Show next payment date
- [ ] Show payment failure message
- [ ] No enterprise SSO or SCIM in the MVP. No custom billing plans or usage-based billing in the MVP. Launch Criteria A new customer can sign up, create a workspace…
- [ ] No enterprise SSO or SCIM in the MVP. No custom billing plans or usage-based billing in the MVP. Launch Criteria A new customer can sign up, create a workspace…

### 8. Pass launch readiness gates

- [ ] Configure production file uploads
- [ ] Enforce workspace data isolation
- [ ] Add auditability for sensitive workspace actions
- [ ] Automate core workflow test coverage
- [ ] Add production error monitoring
- [ ] Add privacy and terms links
- [ ] Validate feedback performance at MVP scale
- [ ] Verify responsive mobile navigation

### Deferred work

- Support duplicate feedback entries
- Apply tags to multiple selected feedback entries
- Add dark mode

## Quality assessment

Completing the roadmap exactly as written would not reliably result in the
described SignalNest MVP. Much of the required product is represented, including
account/workspace access, feedback capture, customer context, themes, search,
collaboration, billing, data isolation, testing, monitoring, responsiveness, and
authoritative completed work. The roadmap nevertheless fails the realization
test for these material reasons:

- Two identical billing items are malformed concatenations of MVP exclusions and
  launch criteria. They are neither understandable nor independently completable.
- Work is grouped inconsistently: customer insight and theme creation are mixed,
  while collaboration and workspace onboarding are combined despite representing
  different outcomes.
- Required behaviors are not always explicit enough to verify end to end,
  including individual notification read handling, successful subscription
  cancellation, and the complete comment/notification flow.
- The duplicated malformed items inflate the roadmap and leave unclear which
  underlying requirements they are intended to satisfy.

This is a quality failure rather than a latency failure. The result is recorded
as returned; no prompt weakening, roadmap-depth reduction, repair call, or
configuration fallback was attempted.

## Verification coverage

- 292 Rails unit, service, controller, integration, and model tests passed with
  2,435 assertions.
- 7 browser/system tests passed with 73 assertions.
- The roadmap regression test confirms analysis, audit, and synthesis remain a
  single model call.
- Tests cover centralized Terra/Low configuration, rejection of High, structured
  Responses output, the 30-second deadline, timeout recovery, deterministic
  reconciliation and completion, and existing loading/error recovery.
