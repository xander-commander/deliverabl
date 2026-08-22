class AutonomousBuild < ApplicationRecord
  STALE_AFTER = 15.minutes

  # Forward-progression order. blocked/failed are terminal error states reached from
  # any of these via #block!/#fail!, not steps in this sequence.
  LIFECYCLE = %w[
    preparing researching_product_category generating_requirements planning
    building verifying_step saving_step preparing_sample_experience
    refreshing_product_presentation deploying final_verification ready
  ].freeze

  RETRY_LIMITS = {
    "preparing" => 2,
    "researching_product_category" => 2,
    "generating_requirements" => 2,
    "planning" => 2,
    "building" => 3,
    "verifying_step" => 3,
    "saving_step" => 2,
    "preparing_sample_experience" => 2,
    "refreshing_product_presentation" => 2,
    "deploying" => 2,
    "final_verification" => 2
  }.freeze

  belongs_to :project
  belongs_to :current_milestone, class_name: "Milestone", optional: true
  has_one :benchmark_brief, dependent: :destroy
  has_one :build_environment, dependent: :destroy
  has_one :deployment, dependent: :destroy
  has_many :qa_reports, dependent: :destroy
  belongs_to :requirements_generation, class_name: "AiGeneration", optional: true
  belongs_to :project_plan_generation, class_name: "AiGeneration", optional: true

  enum :state, {
    preparing: 0,
    researching_product_category: 1,
    generating_requirements: 2,
    planning: 3,
    building: 4,
    verifying_step: 5,
    saving_step: 6,
    preparing_sample_experience: 7,
    refreshing_product_presentation: 8,
    deploying: 9,
    final_verification: 10,
    ready: 11,
    blocked: 12,
    failed: 13
  }

  scope :active, -> { where.not(state: %w[ready blocked failed]) }
  scope :stale, -> { active.where(phase_updated_at: ...STALE_AFTER.ago) }

  def advance_to!(new_state, current_milestone: :unset)
    attributes = {
      state: new_state,
      current_phase_attempt: 0,
      phase_started_at: Time.current,
      phase_updated_at: Time.current
    }
    attributes[:current_milestone] = current_milestone unless current_milestone == :unset
    update!(attributes)
  end

  def record_attempt_failure!(reason)
    increment!(:current_phase_attempt)
    update!(phase_updated_at: Time.current, error_code: reason)
  end

  def exhausted_retries?
    current_phase_attempt >= RETRY_LIMITS.fetch(state, 1)
  end

  def block!(reason:, details: nil)
    update!(state: :blocked, blocked_reason: reason, blocked_details: details, phase_updated_at: Time.current)
  end

  def fail!(error_code:)
    update!(state: :failed, error_code: error_code, phase_updated_at: Time.current)
  end

  def active?
    !ready? && !blocked? && !failed?
  end

  def stale?
    active? && phase_updated_at.present? && phase_updated_at < STALE_AFTER.ago
  end

  def touch_phase!
    update!(phase_updated_at: Time.current)
  end

  def awaiting_requirements?
    generating_requirements? && !project.has_requirements?
  end

  def awaiting_continue_to_build?
    planning? && metadata["planning_applied"].present?
  end

  # The roadmap is applied and reviewed, but the customer hasn't paid yet —
  # distinct from awaiting_continue_to_build? itself so the tracker can tell
  # "ready to review" from "ready to pay" apart, even though both are the
  # same underlying pause.
  def awaiting_payment?
    awaiting_continue_to_build? && !project.purchases.build_and_subscription.paid.exists?
  end

  BUDGET_ALERT_THRESHOLDS = [ 50, 75, 90 ].freeze

  def record_spend!(cents)
    before = spent_cents.to_i
    increment!(:spent_cents, cents)
    warn_on_budget_threshold_crossed!(before)
  end

  def budget_exhausted?
    budget_cents.present? && spent_cents.to_i >= budget_cents
  end

  # Once true (set when a paid Step reopens a finished build), stays true —
  # every subsequent phase run knows to skip the one-time-only initial-build
  # phases (sample experience, presentation polish) and go straight from
  # saving_step to final_verification. See RunPhaseJob#next_lifecycle_state.
  def fix_rebuild?
    metadata["fix_rebuild"].present?
  end

  # Reopens a finished build for a newly-approved $10 Step: adds to the
  # existing spend budget rather than resetting it (so cumulative AI cost
  # tracking across every fix stays intact), and jumps straight to building
  # the fix's milestone.
  def reopen_for_fix!(milestone)
    increment!(:budget_cents, Rails.application.config.x.pricing.step_budget_cents)
    update!(metadata: metadata.merge("fix_rebuild" => true))
    advance_to!(:building, current_milestone: milestone)
  end

  # Every completed milestone is pushed to a review branch, never the repo's default
  # branch, so a human can review/merge on GitHub whenever they choose — but as of
  # Phase 6 that review is informational only and never pauses the build: the chain
  # loops straight into the next incomplete milestone on its own. #review_branch
  # stays populated for the life of the build so the tracker can always link to the
  # latest pushed branch, regardless of current state.
  def review_branch
    metadata["review_branch"]
  end

  STATUS_COPY = {
    "preparing" => "Getting your project ready to build…",
    "researching_product_category" => "Researching comparable products…",
    "generating_requirements" => "Understanding your application…",
    "planning" => "Planning the build…",
    "building" => "Building your application…",
    "verifying_step" => "Verifying the latest changes…",
    "saving_step" => "Saving progress…",
    "preparing_sample_experience" => "Preparing your sample experience…",
    "refreshing_product_presentation" => "Polishing the presentation…",
    "deploying" => "Deploying your application…",
    "final_verification" => "Running final quality checks…",
    "ready" => "Your application is ready.",
    "blocked" => "Blocked — this build needs attention.",
    "failed" => "This build couldn’t continue."
  }.freeze

  def status_headline
    return "Waiting on your project requirements…" if awaiting_requirements?
    return "Your roadmap is ready to review." if awaiting_continue_to_build?

    STATUS_COPY.fetch(state, "Working on your application…")
  end

  private

  def warn_on_budget_threshold_crossed!(spent_before)
    return if budget_cents.blank? || budget_cents.zero?

    BUDGET_ALERT_THRESHOLDS.each do |threshold|
      mark = budget_cents * threshold / 100.0
      next unless spent_before < mark && spent_cents >= mark

      Rails.logger.warn({
        event: "autonomous_build.budget_threshold_crossed",
        autonomous_build_id: id, threshold_percent: threshold, spent_cents: spent_cents, budget_cents: budget_cents
      }.to_json)
    end
  end
end
