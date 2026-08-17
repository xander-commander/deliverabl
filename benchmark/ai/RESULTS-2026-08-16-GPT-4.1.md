# SignalNest MVP production-flow verification — GPT-4.1 — 2026-08-16

## Verdict: FAIL

GPT-4.1 returned the complete structured response in 22.757 seconds, 4.583
seconds faster than Terra Low and within Deliverabl's 30-second limit. It did
not pass the roadmap quality requirements. The normalized result contains an
exact duplicate, several semantic duplicates, overlapping milestones, one
malformed exclusion/launch-criteria item, incorrectly promotes tentative later
work into the MVP, and omits or obscures necessary end-to-end outcomes.

No retry, requirements request, decision request, finalization request, smoke
request, comparison request, or fallback request was made.

## Configuration and request

- Configured model: `gpt-4.1`
- Actual returned model: `gpt-4.1-2025-04-14`
- API: Responses API with strict structured output
- Reasoning parameter: omitted
- Reasoning tokens: 0
- Hard timeout: 30 seconds
- Real requests: 1 maintained-roadmap request
- Requirements/resources: reused from the prior SignalNest flow

The request used the saved generated requirements, existing requirements PDF,
Jira CSV, dashboard image, and project note. The project still had an empty,
unapplied roadmap, so complete-on-creation behavior applied.

## Telemetry

| Metric | GPT-4.1 | Terra Low baseline |
| --- | ---: | ---: |
| Latency | 22.757s | 27.340s |
| Input tokens | 10,009 | 10,135 |
| Output tokens | 4,282 | 3,434 |
| Reasoning tokens | 0 | 617 |
| Estimated cost | $0.054274 | $0.061478 |
| Milestones | 8 | 8 |
| Items | 53 | 47 |
| Latency result | PASS | PASS |
| Quality result | FAIL | FAIL |

The GPT-4.1 estimate uses the current listed rates of $2.00 per million input
tokens and $8.00 per million output tokens. It was about 16.8% faster and 11.7%
cheaper than Terra Low, but used 848 more output tokens.

## Complete normalized roadmap

Checked items were marked complete from authoritative Jira state; unchecked
items were not.

### 1. Workspace Access and Membership

- [ ] Add useful empty states
- [ ] Implement resend invitation option if user never accepts
- [ ] Invite workspace members
- [ ] Add email verification
- [x] Add password reset flow
- [ ] Fix expired invitation refresh behavior
- [ ] Allow workspace owners to remove members
- [x] Build email and password authentication

### 2. Feedback Capture and Management

- [ ] Configure production file uploads
- [ ] Require confirmation before deleting feedback to reduce accidents
- [ ] Filter feedback by status and tags
- [ ] Search feedback by text and narrow large list quickly
- [ ] Reset feedback filters reliably
- [ ] Support rich text formatting in feedback entry and display
- [ ] Duplicate a feedback entry
- [x] Allow users to tag feedback with multiple tags

### 3. Capture and manage customer feedback

- [ ] Show total number of feedback entries for each customer in profile
- [x] Add tags to feedback
- [x] Create manual feedback entry form
- [ ] Change mobile feedback filter experience for usability

### 4. Themes and Insights

- [ ] Create feedback themes
- [ ] Build lightweight insights overview
- [ ] Sort themes by activity
- [ ] Show feedback count per theme
- [ ] Theme detail page should show most recent feedback entries first
- [ ] Add feedback deletion confirmation
- [ ] Filter feedback by status and tags

### 5. Customer Profiles and Context

- [ ] Create customer profiles
- [ ] Show customer feedback history
- [ ] Show last feedback date on customer profile
- [ ] Copy customer email from profile
- [ ] Merge duplicate customer profiles
- [ ] Search feedback

### 6. Team Collaboration and Notifications

- [ ] Support @mentions in comments
- [ ] Show unread mention badge
- [ ] Add mark all notifications read
- [ ] Support rich text formatting in feedback
- [ ] Allow workspace rename
- [x] Add internal comments to feedback

### 7. Subscription and Billing

- [ ] Add subscription checkout
- [ ] Display subscription status
- [ ] Show payment failure message
- [ ] Refresh billing state after cancellation
- [ ] Show next payment date
- [ ] No enterprise SSO or SCIM in the MVP. No custom billing plans or usage-based billing in the MVP. Launch Criteria A new customer can sign up, create a workspace…

### 8. Pass launch readiness gates

- [ ] Add auditability for sensitive workspace actions
- [ ] Enforce workspace data isolation
- [ ] need to test password reset before launch
- [ ] Update favicon
- [ ] Add production error monitoring
- [ ] Verify responsive mobile navigation
- [ ] Add privacy and terms links
- [ ] Automate core workflow test coverage

### Deferred work

- Enable bulk tag application to multiple feedback items
- Add dark mode

## Duplicate and malformed-item assessment

The roadmap fails the no-duplicates requirement:

- `Filter feedback by status and tags` appears exactly twice in different
  milestones.
- `Require confirmation before deleting feedback` and `Add feedback deletion
  confirmation` represent the same outcome.
- `Search feedback by text...` and `Search feedback` represent the same outcome.
- `Support rich text formatting in feedback entry and display` and `Support rich
  text formatting in feedback` represent the same outcome.
- `Allow users to tag feedback with multiple tags` and `Add tags to feedback`
  duplicate the same completed capability.
- `Feedback Capture and Management` and `Capture and manage customer feedback`
  are overlapping milestones rather than distinct outcomes.

The long item beginning `No enterprise SSO or SCIM...` is malformed. It directly
turns exclusions and launch-criteria evidence into a nonsensical billing task.
The item `need to test password reset before launch` also preserves raw note
wording instead of producing a clean outcome-oriented deliverable.

## Missing necessary outcomes

Completing all listed items would not reliably produce the described SignalNest
MVP. Material gaps or ambiguities include:

- workspace creation during onboarding is not a clear deliverable;
- editing feedback with permitted access is absent;
- theme lifecycle states and customer-associated themes are absent;
- the complete individual notification read/recovery behavior is absent;
- subscription cancellation is only represented as refreshing state after
  cancellation, not as a verified end-to-end cancellation capability;
- required loading, success, and error states are reduced to a generic empty-state
  item placed under workspace access;
- usability at several thousand feedback records is not represented;
- sensitive-data and credential handling is not clearly represented beyond the
  broader data-isolation gate.

## Unnecessary or invented scope

The result does not add enterprise infrastructure or unsupported integrations.
However, `Duplicate a feedback entry` was promoted into the active MVP despite
the note describing it tentatively and the saved requirements prioritizing a
focused first version. The duplicate and malformed items also add roadmap volume
without adding meaningful completion coverage.

## Comparison with Terra Low

GPT-4.1 is faster and cheaper. It reduced Terra Low's two identical malformed
billing items to one, but introduced substantially more semantic duplication and
retained the same underlying evidence-fragment failure. Its milestone structure
is less coherent because two feedback-capture milestones overlap and several
items are placed under unrelated outcomes. Neither result passes the realization
test; GPT-4.1's latency and cost improvements do not offset its quality failure.

## Recommendation

Do not ship GPT-4.1 as Deliverabl's MVP planning model based on this result. The
closest tested configuration remains centralized GPT-5.6 Terra with Low
reasoning, one call, and the 30-second timeout, but it also must not be considered
quality-verified yet. Before spending on another model request, add fixture-backed
deterministic regression coverage for evidence-fragment titles, semantic
duplicates, exclusion handling, and the missing realization outcomes. Then use
Terra Low as the next candidate configuration; do not route or add a fallback.

No further paid model experiment was executed.

## Local verification

- 292 Rails unit, service, controller, integration, and model tests passed with
  2,435 assertions.
- 7 browser/system tests passed with 73 assertions.
- The exact GPT-4.1 request is covered by a fixture-backed client test confirming
  the reasoning parameter is absent.
- Existing tests continue to cover the 30-second timeout, one-call roadmap,
  structured output, deterministic reconciliation, completion preservation,
  provenance, multimodal context, and loading/error recovery.
