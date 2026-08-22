class ChangeRequest < ApplicationRecord
  MAX_FIELD_LENGTH = 4_000

  # Each kind asks a different set of questions — a fix, a new feature, and a visual
  # change genuinely call for different information up front.
  QUESTIONS_BY_KIND = {
    "fix" => {
      description: "What's not working the way it should?",
      desired_outcome: "How should it behave instead?"
    },
    "test" => {
      description: "What should Deliverabl verify is working correctly?",
      desired_outcome: "What does 'working correctly' look like here?"
    },
    "feature" => {
      description: "What would you like added?",
      desired_outcome: "What should someone be able to do when this is finished?",
      inspiration_reference: "Does another app already do something like this well? Paste a link or describe it (e.g. \"like how Airbnb does X when you do Y\"), or attach a screenshot below."
    },
    "design" => {
      description: "What would you like to look or feel different?",
      inspiration_reference: "Is there a design you're inspired by that you'd like to imitate? Paste a link, or attach a screenshot below."
    }
  }.freeze
  SHARED_QUESTION = { preserve_notes: "Anything we should preserve or avoid changing?" }.freeze

  belongs_to :project
  belongs_to :user
  has_many_attached :resources
  has_many :change_request_notes, dependent: :destroy
  has_many :project_notes, through: :change_request_notes
  has_one :milestone, dependent: :nullify
  has_one :purchase, dependent: :nullify

  # scoped: Deliverabl has summarized the work and a price, awaiting the customer's
  # approval and payment. in_progress: paid and building. See Ai::ScopeChangeRequest
  # and Purchases::ChargeStep.
  enum :status, { submitted: 0, in_progress: 1, completed: 2, scoped: 3 }
  enum :kind, { fix: 0, test: 3, feature: 1, design: 2 }

  validates :description, presence: true, length: { maximum: MAX_FIELD_LENGTH }
  validates :desired_outcome, :preserve_notes, :inspiration_reference, length: { maximum: MAX_FIELD_LENGTH }
  validate :resources_are_supported_types

  private

  def resources_are_supported_types
    resources.each do |resource|
      next if Project::MATERIAL_IMAGE_TYPES.include?(resource.content_type) || Project.supported_document?(resource)

      errors.add(:resources, "must be an image, PDF, or CSV file")
    end
  end
end
