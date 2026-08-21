class BenchmarkBrief < ApplicationRecord
  belongs_to :autonomous_build
  belongs_to :generation, class_name: "AiGeneration", optional: true

  validates :summary_text, presence: true

  # Renders the persisted digest into the shape other Ai:: services expect as
  # extra context text. Those services are called unchanged; this just gives them
  # one more paragraph of input describing the product-quality bar to build toward.
  def to_prompt_fragment
    return "" if summary_text.blank?

    <<~FRAGMENT.strip
      Product category benchmark (for context, not a cloning instruction — the
      customer's own requirements remain authoritative; never copy branding, logos,
      proprietary text/assets, or reproduce another product's interface):

      #{summary_text}
    FRAGMENT
  end
end
