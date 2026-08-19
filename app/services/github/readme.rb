module Github
  class Readme
    SECTION_NAMES = {
      "project overview" => :overview,
      "target users" => :target_users,
      "problem" => :problem,
      "goals" => :goals,
      "core requirements" => :core_requirements,
      "key workflows" => :key_workflows,
      "required for completion" => :required_for_completion,
      "constraints and considerations" => :constraints,
      "completion and launch criteria" => :completion_criteria
    }.freeze
    EXTERNAL_SERVICE_PATTERN = /\b(api|integration|external service|provider|hosting|hosted|deploy|render|stripe|s3|aws|sendgrid|mailgun|postmark|twilio|cloudflare|vercel|oauth)\b/i
    SECRET_VALUE_PATTERN = %r{
      (?:\b(?:api[_ -]?key|client[_ -]?secret|password|access[_ -]?token|refresh[_ -]?token|private[_ -]?key|database[_ -]?url)\b\s*(?:=|:)\s*[`"']?\S+)
      |(?:\b[A-Z][A-Z0-9_]*(?:SECRET|TOKEN|PASSWORD|KEY|DATABASE_URL)\s*=\s*\S+)
      |(?:\b(?:gh[pousr]_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{20,}))
      |(?:\b(?:postgres(?:ql)?|mysql):\/\/[^\s:@]+:[^\s@]+@)
    }ix
    PERSONAL_DATA_PATTERN = /\b\d{3}-\d{2}-\d{4}\b|\b(?:\d[ -]*?){13,19}\b|\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/i

    def initialize(project:, requirements:)
      @project = project
      @sections = parse(requirements.to_s)
    end

    def render
      parts = [ "# #{safe_title}", introduction ]
      add_text_section(parts, "Overview", sections[:overview])
      add_list_section(parts, "Who It's For", sections[:target_users])
      add_text_section(parts, "The Problem", sections[:problem])
      add_list_section(parts, "Planned Capabilities", planned_capabilities,
        preface: "This project is being built to provide:")
      add_list_section(parts, "Technology and Architecture", technical_direction)
      add_list_section(parts, "External Services", external_services)
      parts << "## Development\n\nThis project is being planned and built through Deliverabl. The capabilities described above are planned project scope and may not be implemented yet."
      parts.compact_blank.join("\n\n").strip << "\n"
    end

    private

    attr_reader :project, :sections

    def parse(document)
      parsed = Hash.new { |hash, key| hash[key] = [] }
      current = nil
      in_private_key = false

      document.each_line do |line|
        in_private_key = true if line.match?(/-----BEGIN .*PRIVATE KEY-----/i)
        if in_private_key
          in_private_key = false if line.match?(/-----END .*PRIVATE KEY-----/i)
          next
        end

        if (heading = line.match(/^##\s+(.+?)\s*$/))
          current = SECTION_NAMES[heading[1].downcase]
          next
        end
        next unless current

        value = line.sub(/^\s*[-*]\s+/, "").strip
        next if value.blank? || sensitive?(value) || value.match?(/\ANone identified from the supplied answers\.\z/i)

        parsed[current] << value
      end
      parsed.transform_values { |values| values.uniq.first(20) }
    end

    def safe_title
      project.name.to_s.gsub(/[\r\n#]+/, " ").squish.presence || "Project"
    end

    def introduction
      value = sections[:overview]&.join(" ").presence || sections[:problem]&.join(" ").presence
      value || "Project documentation derived from the finalized requirements."
    end

    def planned_capabilities
      %i[goals core_requirements key_workflows required_for_completion]
        .flat_map { |key| sections[key] || [] }
        .uniq
        .first(24)
    end

    def technical_direction
      constraints.reject { |item| item.match?(EXTERNAL_SERVICE_PATTERN) }
    end

    def external_services
      constraints.select { |item| item.match?(EXTERNAL_SERVICE_PATTERN) }
    end

    def constraints
      sections[:constraints] || []
    end

    def add_text_section(parts, title, values)
      content = Array(values).join(" ").presence
      parts << "## #{title}\n\n#{content}" if content
    end

    def add_list_section(parts, title, values, preface: nil)
      items = Array(values).compact_blank
      return if items.empty?

      body = items.map { |item| "- #{item}" }.join("\n")
      body = "#{preface}\n\n#{body}" if preface
      parts << "## #{title}\n\n#{body}"
    end

    def sensitive?(value)
      value.match?(SECRET_VALUE_PATTERN) || value.match?(PERSONAL_DATA_PATTERN)
    end
  end
end
