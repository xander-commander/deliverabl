module Ai
  module FreshRoadmapContract
    MODES = %w[substantial_fresh compact_fresh existing_update].freeze
    MIN_MILESTONE_COUNT = 7
    MIN_ITEMS_PER_MILESTONE = 7
    MIN_TOTAL_ITEMS = MIN_MILESTONE_COUNT * MIN_ITEMS_PER_MILESTONE
    MARKETING_MILESTONE_NAME = "Marketing Website".freeze
    MARKETING_INAPPLICABLE_PATTERN = /\b(?:internal[- ]only|internal tool|back[- ]office|infrastructure project|command[- ]line|cli tool|backend service|api[- ]only)\b|\b(?:build|create|develop|maintain)\s+(?:an?\s+)?(?:script|library|software package|sdk|daemon)\b|\b(?:script|library|software package|sdk|daemon)\s+project\b/i
    MARKETING_BOUNDARY_PATTERN = /\b(?:authentication system|sign[- ]?up system|database setup|data model(?:ing)?|workspace architecture|workspace setup|application foundation|app foundation|dashboard implementation|billing infrastructure|business logic)\b|\b(?:build|implement|create|set up|establish|configure)\s+(?:an?\s+|the\s+)?(?:authentication|database|workspace|application dashboard|billing)\b/i
    MARKETING_MILESTONE_PATTERN = /\b(?:marketing (?:website|site)|public (?:website|site)|landing (?:page|site))\b/i
    MARKETING_PRICING_PATTERN = /\b(?:pricing|price|plans?|commercial terms|availability|early[- ]access offer)\b|\$\s*0\b/i
    MARKETING_FINAL_CTA_PATTERN = /\b(?:final|closing)\b.{0,60}\b(?:call[- ]to[- ]action|cta|conversion)\b|\bconversion\s+(?:sections?|content|treatment)\b/i
    MARKETING_PRICING_BEFORE_CTA_PATTERN = /\b(?:pricing|price|plans?|commercial terms|availability)\b.*\b(?:before|preced(?:e|es|ing))\b.*\b(?:final|closing)?\s*(?:call[- ]to[- ]action|cta|conversion)\b/i
    MARKETING_EARLY_ACCESS_PATTERN = /\bearly[- ]access\b/i
    MARKETING_FREE_PATTERN = /(?:\$\s*0\b|\bfree\b)/i
    MARKETING_SINGLE_OFFER_PATTERN = /\b(?:single|one|simple|no tiers?)\b/i
    MARKETING_NO_CARD_PATTERN = /\bno (?:credit )?card\b/i
    MARKETING_PRICING_NOTICE_PATTERN = /\b(?:advance notice|pricing changes?|future (?:paid )?plans?)\b/i
    MARKETING_PRICING_SUPPORT_PATTERN = /\b(?:early[- ]access|\$\s*0|free|offer|included|no (?:credit )?card|advance notice|pricing changes?|future (?:paid )?plans?)\b/i
    GENERIC_FILLER_PATTERN = /\A(?:
      (?:build|complete|implement)\s+(?:the\s+)?(?:core|main|remaining)?\s*(?:application|project|product)?\s*(?:functionality|features?)|
      (?:polish|test|validate|verify|finish)\s+(?:the\s+)?(?:application|project|product|everything|all\s+workflows)|
      (?:ensure|complete)\s+(?:overall\s+)?(?:quality|readiness|launch\s+readiness)
    )\z/ix
    UNSUPPORTED_UNLESS_CONFIRMED = [
      [ /\b(?:public\s+)?(?:rest|graphql)\s+api\b/i, /\b(?:public\s+)?(?:rest|graphql)\s+api\b/i ],
      [ /\b(?:developer|technical|design)\s+(?:documentation|docs)|document\b.*\bhandoff\b/i, /\b(?:documentation|docs|handoff)\b/i ],
      [ /\bmicroservices?\b/i, /\bmicroservices?\b/i ],
      [ /\b(?:observability|error monitoring|audit log(?:ging)?|rate limiting|anti-abuse)\b/i, /\b(?:observability|monitoring|audit log|rate limit|anti-abuse)\b/i ],
      [ /\b(?:admin tool|admin console|rails console tool)\b/i, /\b(?:admin tool|admin console|rails console)\b/i ],
      [ /\b(?:workspace )?(?:logo|avatar|branding)\b/i, /\b(?:logo|avatar|branding)\b/i ],
      [ /\b(?:workspace switcher|multi-workspace|all workspaces.*belongs)\b/i, /\b(?:workspace switcher|multi-workspace|multiple workspaces)\b/i ],
      [ /\b(?:data export|export.*csv|gdpr|account deletion)\b/i, /\b(?:data export|export|gdpr|account deletion|delete (?:their )?account)\b/i ],
      [ /\b(?:custom domain|configure domain)\b/i, /\b(?:custom domain|domain name|configure domain)\b/i ],
      [ /\b(?:privacy|terms|legal)\s+(?:links?|page)|\bhelp\/about page\b/i, /\b(?:privacy|terms|legal|help page|about page)\b/i ]
    ].freeze

    MODE_SCHEMA = {
      type: "string",
      enum: MODES,
      description: "Classify this response as a substantial fresh roadmap, a genuinely compact fresh roadmap, or a conservative existing-roadmap update."
    }.freeze

    def self.substantial_fresh_candidate?(project:, context:)
      return false if meaningful_existing_roadmap?(project)

      text = context.to_s
      text.match?(/\bsubstantial\b/i) || (
        text.length >= 1_000 && text.match?(/\b(?:app|application|platform|portal|saas|software|system)\b/i)
      )
    end

    def self.schema_for(schema, collection_key:, substantial_fresh:, marketing_site: false)
      return schema unless substantial_fresh

      constrained = schema.deep_dup
      constrained.dig(:properties, :roadmap_mode)[:enum] = [ "substantial_fresh" ]
      groups = constrained.dig(:properties, collection_key)
      groups[:minItems] = MIN_MILESTONE_COUNT + (marketing_site ? 1 : 0)
      constrained
    end

    def self.marketing_site_appropriate?(project:, context:)
      return false if meaningful_existing_roadmap?(project)

      !context.to_s.match?(MARKETING_INAPPLICABLE_PATTERN)
    end

    def self.validate!(project:, mode:, milestones:, context: nil)
      return if mode.blank?
      unless MODES.include?(mode)
        raise InvalidResponseError, "Deliverabl returned an invalid roadmap classification. Please try again."
      end

      meaningful_existing_roadmap = meaningful_existing_roadmap?(project)
      if mode == "existing_update" && !meaningful_existing_roadmap
        raise InvalidResponseError, "Deliverabl treated a fresh project as an existing-roadmap update. Please try again."
      end
      return unless mode == "substantial_fresh" && !meaningful_existing_roadmap

      groups = Array(milestones)
      marketing_site = marketing_site_appropriate?(project: project, context: context)
      if marketing_site
        validate_marketing_milestone!(groups)
      end
      application_groups = marketing_site ? groups.drop(1) : groups

      if application_groups.size < MIN_MILESTONE_COUNT
        qualifier = marketing_site ? " application milestones after Marketing Website" : " milestones"
        raise InvalidResponseError, "A substantial fresh roadmap must contain at least #{MIN_MILESTONE_COUNT}#{qualifier}. Please try again."
      end

      item_counts = application_groups.map { |milestone| Array(milestone[:items] || milestone["items"]).size }
      if item_counts.any? { |count| count < MIN_ITEMS_PER_MILESTONE }
        shallow = application_groups.zip(item_counts).filter_map do |milestone, count|
          next unless count < MIN_ITEMS_PER_MILESTONE

          name = (milestone[:name] || milestone["name"]).to_s.squish
          "#{name.presence || 'Untitled milestone'} (#{count})"
        end
        raise InvalidResponseError,
          "Every milestone in a substantial fresh roadmap must contain at least #{MIN_ITEMS_PER_MILESTONE} meaningful items after duplicate and scope reconciliation. Too shallow: #{shallow.join(', ')}. Please try again."
      end
      if item_counts.sum < MIN_TOTAL_ITEMS
        raise InvalidResponseError, "A substantial fresh roadmap must contain at least #{MIN_TOTAL_ITEMS} meaningful application items#{' after Marketing Website' if marketing_site}. Please try again."
      end
      if item_counts.count(MIN_ITEMS_PER_MILESTONE) > application_groups.size / 2
        raise InvalidResponseError,
          "A substantial fresh roadmap clustered most milestones at the #{MIN_ITEMS_PER_MILESTONE}-item minimum instead of sizing them from their actual complexity. Please try again."
      end

      names = groups.flat_map { |milestone| Array(milestone[:items] || milestone["items"]) }
        .map { |item| (item[:name] || item["name"]).to_s.squish }
      if names.any? { |name| name.match?(GENERIC_FILLER_PATTERN) }
        raise InvalidResponseError, "A substantial fresh roadmap contained vague filler instead of concrete product work. Please try again."
      end
      if names.map(&:downcase).uniq.size != names.size
        raise InvalidResponseError, "A substantial fresh roadmap contained duplicate work items. Please try again."
      end
      unsupported = names.find do |name|
        UNSUPPORTED_UNLESS_CONFIRMED.any? do |item_pattern, support_pattern|
          name.match?(item_pattern) && !context.to_s.match?(support_pattern)
        end
      end
      if unsupported
        raise InvalidResponseError, "A substantial fresh roadmap invented unsupported functionality: #{unsupported}. Please try again."
      end
    end

    def self.validate_marketing_milestone!(groups)
      first = groups.first
      first_name = (first&.dig(:name) || first&.dig("name")).to_s.squish
      unless first_name == MARKETING_MILESTONE_NAME
        raise InvalidResponseError, "A qualifying substantial fresh application must begin with one dedicated #{MARKETING_MILESTONE_NAME} milestone. Please try again."
      end

      duplicates = groups.drop(1).count do |milestone|
        (milestone[:name] || milestone["name"]).to_s.squish.match?(MARKETING_MILESTONE_PATTERN)
      end
      if duplicates.positive?
        raise InvalidResponseError, "A fresh application roadmap must contain only one dedicated #{MARKETING_MILESTONE_NAME} milestone. Please try again."
      end

      marketing_items = Array(first[:items] || first["items"])
      if marketing_items.empty?
        raise InvalidResponseError, "#{MARKETING_MILESTONE_NAME} must contain meaningful outcomes for a complete public experience. Please try again."
      end

      pricing_index = marketing_items.index { |item| (item[:name] || item["name"]).to_s.match?(MARKETING_PRICING_PATTERN) }
      unless pricing_index
        raise InvalidResponseError, "#{MARKETING_MILESTONE_NAME} must include an evidence-safe pricing section at the end of the public page. Please try again."
      end

      final_cta_index = marketing_items.each_index.find do |index|
        index > pricing_index && (marketing_items[index][:name] || marketing_items[index]["name"]).to_s.match?(MARKETING_FINAL_CTA_PATTERN)
      end
      pricing_end_index = final_cta_index || pricing_index + 1
      pricing_section = marketing_items[pricing_index...pricing_end_index]
      pricing_name = pricing_section.map { |item| item[:name] || item["name"] }.join(" ")
      required_pricing_details = [
        MARKETING_EARLY_ACCESS_PATTERN, MARKETING_FREE_PATTERN, MARKETING_SINGLE_OFFER_PATTERN,
        MARKETING_NO_CARD_PATTERN, MARKETING_PRICING_NOTICE_PATTERN
      ]
      unless required_pricing_details.all? { |pattern| pricing_name.match?(pattern) }
        raise InvalidResponseError, "#{MARKETING_MILESTONE_NAME} pricing must specify one simple free $0 early-access offer, no credit card, and advance notice of future pricing changes. Please try again."
      end

      pricing_support_only = pricing_section.drop(1).all? do |item|
        (item[:name] || item["name"]).to_s.match?(MARKETING_PRICING_SUPPORT_PATTERN)
      end
      next_name = (marketing_items[pricing_end_index]&.dig(:name) || marketing_items[pricing_end_index]&.dig("name")).to_s
      unless pricing_name.match?(MARKETING_PRICING_BEFORE_CTA_PATTERN) ||
          (pricing_support_only && next_name.match?(MARKETING_FINAL_CTA_PATTERN))
        raise InvalidResponseError, "#{MARKETING_MILESTONE_NAME} must place pricing immediately before the final CTA, followed by the footer. Please try again."
      end

      misplaced = marketing_items.find do |item|
        (item[:name] || item["name"]).to_s.match?(MARKETING_BOUNDARY_PATTERN)
      end
      if misplaced
        name = (misplaced[:name] || misplaced["name"]).to_s.squish
        raise InvalidResponseError, "#{MARKETING_MILESTONE_NAME} contains application implementation work that belongs in a later milestone: #{name}. Please try again."
      end
    end
    private_class_method :validate_marketing_milestone!

    def self.meaningful_existing_roadmap?(project)
      project.milestones.joins(:milestone_items).exists?
    end
    private_class_method :meaningful_existing_roadmap?
  end
end
