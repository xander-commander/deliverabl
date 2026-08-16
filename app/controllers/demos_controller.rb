require "base64"
require "digest"

class DemosController < ApplicationController
  DEMO_WORKSPACE_COOKIE = :deliverabl_demo_workspace
  DEMO_VIDEO = Base64.decode64("AAAAIGZ0eXBpc29tAAACAGlzb21pc28yYXZjMW1wNDEAAAAIZnJlZQAAAAhtZGF0AAAA1m1vb3YAAABsbXZoZAAAAAAAAAAAAAAAAAAAA+gAAAAAAAEAAAEAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIAAABidWR0YQAAAFptZXRhAAAAAAAAACFoZGxyAAAAAAAAAABtZGlyYXBwbAAAAAAAAAAAAAAAAC1pbHN0AAAAJal0b28AAAAdZGF0YQAAAAEAAAAATGF2ZjU3LjQxLjEwMA==").freeze
  DEFAULT_NOTE = "Demo notes are saved here just like they are in a real project.".freeze
  SIGNALNEST_NOTE = <<~NOTE.strip.freeze
    need to add resend invite option if someone never accepts

    workspace owner should probably be able to rename the workspace too

    feedback search needs a clear button to reset all the filters

    would be nice to duplicate a feedback entry sometimes

    need bulk tagging eventually, selecting a few feedback items and adding the same tag

    theme page should probably show newest feedback first

    customer profile needs last feedback date somewhere

    also maybe show total number of feedback entries for that customer

    mentions need an unread indicator

    need mark notification as read too

    billing page should show when the next payment is

    need a better message when a payment fails

    mobile feedback filters are kinda annoying right now

    empty customer profile looks weird, needs a proper empty state

    need to test password reset before launch

    also test inviting someone and removing them again

    favicon needs updating

    need to setup s3 for uploads

    probably need error monitoring before production

    maybe dark mode later not important

    footer still needs privacy and terms links
  NOTE
  PERSONAL_PROJECT = {
    "project_name" => "SignalNest",
    "context_name" => "Personal project",
    "role_type" => "developer",
    "deadline" => 30.days.from_now.to_date.iso8601,
    "milestones" => [
      {
        "name" => "Foundation",
        "status" => "completed",
        "completed_date" => 7.days.ago.to_date.iso8601,
        "target_date" => "",
        "items" => [
          { "name" => "Define the product", "completed" => true },
          { "name" => "Create the repository", "completed" => true },
          { "name" => "Set up the database", "completed" => true }
        ]
      },
      {
        "name" => "Build the first release",
        "status" => "current",
        "completed_date" => "",
        "target_date" => 7.days.from_now.to_date.iso8601,
        "items" => [
          { "name" => "Build the core workflow", "completed" => true },
          { "name" => "Test the main user journey", "completed" => false },
          { "name" => "Deploy the application", "completed" => false }
        ]
      },
      {
        "name" => "Launch to customers",
        "status" => "upcoming",
        "completed_date" => "",
        "target_date" => 14.days.from_now.to_date.iso8601,
        "items" => [
          { "name" => "Write the launch page", "completed" => false },
          { "name" => "Invite early customers", "completed" => false },
          { "name" => "Collect launch feedback", "completed" => false }
        ]
      },
      {
        "name" => "Improve and grow",
        "status" => "later",
        "completed_date" => "",
        "target_date" => 30.days.from_now.to_date.iso8601,
        "items" => [
          { "name" => "Review customer feedback", "completed" => false },
          { "name" => "Prioritize improvements", "completed" => false },
          { "name" => "Plan the next release", "completed" => false }
        ]
      }
    ]
  }.freeze

  CLIENT_PROJECT = {
    "project_name" => "Acme website refresh",
    "context_name" => "Client project",
    "role_type" => "developer",
    "deadline" => 30.days.from_now.to_date.iso8601,
    "milestones" => [
      {
        "name" => "Discovery and direction",
        "status" => "completed",
        "completed_date" => 7.days.ago.to_date.iso8601,
        "target_date" => "",
        "items" => [
          { "name" => "Complete the kickoff", "completed" => true },
          { "name" => "Approve the site map", "completed" => true },
          { "name" => "Approve the visual direction", "completed" => true }
        ]
      },
      {
        "name" => "Design and build",
        "status" => "current",
        "completed_date" => "",
        "target_date" => 7.days.from_now.to_date.iso8601,
        "items" => [
          { "name" => "Design the key pages", "completed" => true },
          { "name" => "Build responsive layouts", "completed" => false },
          { "name" => "Connect the contact form", "completed" => false }
        ]
      },
      {
        "name" => "Client review",
        "status" => "upcoming",
        "completed_date" => "",
        "target_date" => 14.days.from_now.to_date.iso8601,
        "items" => [
          { "name" => "Share the review link", "completed" => false },
          { "name" => "Collect client feedback", "completed" => false },
          { "name" => "Complete final revisions", "completed" => false }
        ]
      },
      {
        "name" => "Launch and handoff",
        "status" => "later",
        "completed_date" => "",
        "target_date" => 30.days.from_now.to_date.iso8601,
        "items" => [
          { "name" => "Run launch checks", "completed" => false },
          { "name" => "Publish the website", "completed" => false },
          { "name" => "Deliver the handoff guide", "completed" => false }
        ]
      }
    ]
  }.freeze

  COOP_PROJECT = CLIENT_PROJECT.deep_merge(
    "project_name" => "Mobile app launch sprint",
    "context_name" => "Northstar product team",
    "milestones" => [
      { "name" => "Launch planning", "status" => "completed", "completed_date" => 7.days.ago.to_date.iso8601, "target_date" => "", "items" => [ { "name" => "Confirm launch scope", "completed" => true }, { "name" => "Assign owners", "completed" => true } ] },
      { "name" => "Build and QA", "status" => "current", "completed_date" => "", "target_date" => 7.days.from_now.to_date.iso8601, "items" => [ { "name" => "Complete release candidate", "completed" => true }, { "name" => "Run device QA", "completed" => false }, { "name" => "Prepare release notes", "completed" => false } ] },
      { "name" => "Launch day", "status" => "upcoming", "completed_date" => "", "target_date" => 14.days.from_now.to_date.iso8601, "items" => [ { "name" => "Publish the release", "completed" => false }, { "name" => "Watch launch metrics", "completed" => false } ] }
    ]
  ).freeze

  COMPLETED_PROJECT = PERSONAL_PROJECT.deep_merge(
    "project_name" => "Launch customer portal",
    "context_name" => "Completed project",
    "deadline" => 5.days.ago.to_date.iso8601,
    "milestones" => PERSONAL_PROJECT["milestones"].map.with_index do |milestone, index|
      milestone.deep_merge(
        "status" => "completed",
        "completed_date" => (12 - index * 2).days.ago.to_date.iso8601,
        "target_date" => "",
        "items" => milestone["items"].map { |item| item.merge("completed" => true) }
      )
    end
  ).freeze

  def dashboard
    if user_signed_in?
      redirect_to dashboard_path
      return
    end

    if (demo_user = resumable_demo_user)
      sign_in(demo_user)
      redirect_to dashboard_path, notice: "Welcome back to your private demo workspace."
      return
    end

    demo_user = User.transaction { provision_demo_workspace }
    remember_demo_workspace(demo_user)
    sign_in(demo_user)
    session[:reset_demo_theme] = true
    redirect_to dashboard_path, notice: "Welcome to your private demo workspace. Invitations and uploads are disabled."
  end

  def show
    redirect_to demo_dashboard_path
  end

  def tracker
    redirect_to demo_dashboard_path
  end

  def start_project
    if current_user&.demo_account?
      sign_out(current_user)
    elsif user_signed_in?
      redirect_to dashboard_path
      return
    end

    redirect_to new_user_registration_path
  end

  def ended
  end

  private

  def resumable_demo_user
    demo_user_id = cookies.encrypted[DEMO_WORKSPACE_COOKIE]
    return if demo_user_id.blank?

    demo_user = User.find_by(id: demo_user_id, demo_account: true)
    if demo_user&.demo_expires_at&.future?
      sync_demo_notifications(demo_user)
      return demo_user
    end

    cookies.delete(DEMO_WORKSPACE_COOKIE)
    nil
  end

  def sync_demo_notifications(demo_user)
    if demo_user.notifications.none?
      project_ids = demo_user.accessible_projects.where.not(project_kind: :personal_project).select(:id)
      activities = ProjectActivity.includes(:user).where(project_id: project_ids).where.not(user_id: demo_user.id).order(occurred_at: :desc).limit(5)
      rows = activities.map do |activity|
        {
          user_id: demo_user.id,
          project_id: activity.project_id,
          project_activity_id: activity.id,
          title: "#{activity.user&.display_name || "Someone"} #{activity.sentence}",
          created_at: activity.occurred_at,
          updated_at: activity.occurred_at
        }
      end

      Notification.insert_all!(rows) if rows.any?
    end

    demo_user.notifications.recent_first.offset(5).delete_all
  end

  def remember_demo_workspace(demo_user)
    cookies.encrypted[DEMO_WORKSPACE_COOKIE] = {
      value: demo_user.id,
      expires: demo_user.demo_expires_at,
      httponly: true,
      same_site: :lax,
      secure: Rails.env.production?
    }
  end

  def provision_demo_workspace
    token = SecureRandom.hex(6)
    now = Time.current
    expires_at = 1.hour.from_now
    users = insert_demo_users(token, now, expires_at)
    project_specs = demo_project_specs(users)
    projects = insert_demo_projects(project_specs, now)
    insert_demo_memberships_and_notes(project_specs, projects, now)
    milestones, milestone_metadata = insert_demo_milestones(project_specs, projects, now)
    items, item_metadata = insert_demo_items(milestone_metadata, milestones, now)
    activities = insert_demo_activities(project_specs, projects, milestone_metadata, milestones, item_metadata, items, now)
    insert_demo_notifications(project_specs, projects, activities)
    attach_demo_resources(projects, now)

    User.find(users.fetch(:owner).fetch("id"))
  end

  def insert_demo_users(token, now, expires_at)
    rows = [
      { key: :owner, full_name: "Demo Builder", username: "demo_#{token}", email: "demo-#{token}@example.test" },
      { key: :coop_collaborator, full_name: "Jordan Lee", username: "demo_#{token}_jordan", email: "jordan-#{token}@example.test" },
      { key: :studio_owner, full_name: "Maya Chen", username: "demo_#{token}_maya", email: "maya-#{token}@example.test" }
    ]
    result = User.insert_all!(rows.map do |row|
      row.except(:key).merge(
        encrypted_password: "",
        time_zone: "Pacific Time (US & Canada)",
        terms_accepted_at: now,
        terms_version: User::CURRENT_TERMS_VERSION,
        role: User.roles.fetch("member"),
        demo_account: true,
        demo_expires_at: expires_at,
        created_at: now,
        updated_at: now
      )
    end, returning: %w[id email])
    users_by_email = result.to_a.index_by { |user| user.fetch("email") }

    rows.to_h do |row|
      inserted_user = users_by_email.fetch(row.fetch(:email))
      [ row.fetch(:key), inserted_user.merge("email" => row.fetch(:email), "full_name" => row.fetch(:full_name)) ]
    end
  end

  def demo_project_specs(users)
    shared_source = COOP_PROJECT.deep_merge("project_name" => "Community marketplace", "context_name" => "Shared with you")
    client_shared_source = CLIENT_PROJECT.deep_merge("project_name" => "Boutique brand launch", "context_name" => "Maya Chen Studio")
    [
      [ :personal, :owner, PERSONAL_PROJECT.deep_merge("milestones" => []), :personal_project, nil, nil ],
      [ :coop, :owner, COOP_PROJECT, :coop_project, :coop_collaborator, :collaborator ],
      [ :client, :owner, CLIENT_PROJECT, :client_project, nil, nil ],
      [ :completed, :owner, COMPLETED_PROJECT, :personal_project, nil, nil ],
      [ :shared, :studio_owner, shared_source, :coop_project, :owner, :collaborator ],
      [ :client_shared, :studio_owner, client_shared_source, :client_project, :owner, :commenter ]
    ].map do |key, owner_key, source, kind, member_key, member_role|
      { key: key, owner: users.fetch(owner_key), source: source, kind: kind, collaborator: users[member_key], member_role: member_role }
    end
  end

  def insert_demo_projects(specs, now)
    result = Project.insert_all!(specs.map do |spec|
      source = spec.fetch(:source)
      kind = spec.fetch(:kind)
      {
        creator_id: spec.dig(:owner, "id"),
        name: source.fetch("project_name"),
        client_name: kind == :personal_project ? "My project" : source.fetch("context_name"),
        source_type: Project.source_types.fetch("organic"),
        role_type: Project.role_types.fetch(source.fetch("role_type")),
        deadline: source.fetch("deadline"),
        visibility: Project.visibilities.fetch("private_project"),
        share_token: SecureRandom.urlsafe_base64(18),
        project_kind: Project.project_kinds.fetch(kind.to_s),
        client_access: Project.client_accesses.fetch(spec[:member_role] == :commenter ? "view_and_comment" : "view_only"),
        slug: source.fetch("project_name").parameterize,
        created_at: now,
        updated_at: now
      }
    end, returning: %w[id creator_id slug])
    projects_by_identity = result.to_a.index_by { |project| [ project.fetch("creator_id"), project.fetch("slug") ] }

    specs.to_h do |spec|
      identity = [ spec.dig(:owner, "id"), spec.dig(:source, "project_name").parameterize ]
      [ spec.fetch(:key), projects_by_identity.fetch(identity) ]
    end
  end

  def insert_demo_memberships_and_notes(specs, projects, now)
    coop_specs = specs.select { |spec| spec[:collaborator] }
    ProjectMembership.insert_all!(coop_specs.map do |spec|
      {
        project_id: projects.dig(spec.fetch(:key), "id"),
        user_id: spec.dig(:collaborator, "id"),
        email: spec.dig(:collaborator, "email"),
        role: ProjectMembership.roles.fetch(spec.fetch(:member_role).to_s),
        created_at: now,
        updated_at: now
      }
    end)
    ProjectNote.insert_all!(specs.map do |spec|
      {
        project_id: projects.dig(spec.fetch(:key), "id"),
        user_id: spec.dig(:owner, "id"),
        body: spec.fetch(:key) == :personal ? SIGNALNEST_NOTE : DEFAULT_NOTE,
        created_at: now,
        updated_at: now
      }
    end)
  end

  def insert_demo_milestones(specs, projects, now)
    metadata = specs.flat_map do |spec|
      spec.dig(:source, "milestones").map.with_index do |milestone, index|
        { spec: spec, project_id: projects.dig(spec.fetch(:key), "id"), data: milestone, position: index + 1 }
      end
    end
    result = Milestone.insert_all!(metadata.map do |entry|
      data = entry.fetch(:data)
      status = data.fetch("status") == "later" ? "upcoming" : data.fetch("status")
      {
        project_id: entry.fetch(:project_id),
        name: data.fetch("name"),
        status: Milestone.statuses.fetch(status),
        position: entry.fetch(:position),
        due_date: data.fetch("target_date").presence,
        completed_at: data.fetch("completed_date").presence,
        created_at: now,
        updated_at: now
      }
    end, returning: %w[id project_id position])
    milestones = result.to_a.index_by { |milestone| [ milestone.fetch("project_id"), milestone.fetch("position") ] }
    [ milestones, metadata ]
  end

  def insert_demo_items(milestone_metadata, milestones, now)
    metadata = milestone_metadata.flat_map do |milestone_entry|
      data = milestone_entry.fetch(:data)
      milestone_id = milestones.fetch([ milestone_entry.fetch(:project_id), milestone_entry.fetch(:position) ]).fetch("id")
      extra_items = realistic_demo_items(milestone_entry.dig(:spec, :kind), milestone_entry.fetch(:position) - 1, completed: data.fetch("status") == "completed")
      (data.fetch("items") + extra_items).map.with_index do |item, index|
        { milestone_entry: milestone_entry, milestone_id: milestone_id, data: item, position: index + 1 }
      end
    end
    result = MilestoneItem.insert_all!(metadata.map do |entry|
      {
        milestone_id: entry.fetch(:milestone_id),
        name: entry.dig(:data, "name"),
        completed: entry.dig(:data, "completed"),
        position: entry.fetch(:position),
        created_at: now,
        updated_at: now
      }
    end, returning: %w[id milestone_id position])
    items = result.to_a.index_by { |item| [ item.fetch("milestone_id"), item.fetch("position") ] }
    [ items, metadata ]
  end

  def insert_demo_activities(specs, projects, milestone_metadata, milestones, item_metadata, items, now)
    milestone_rows = milestone_metadata.map do |entry|
      spec = entry.fetch(:spec)
      data = entry.fetch(:data)
      collaborator = spec[:member_role] == :collaborator ? spec[:collaborator] : nil
      actor = collaborator && entry.fetch(:position).even? ? collaborator : spec.fetch(:owner)
      milestone = milestones.fetch([ entry.fetch(:project_id), entry.fetch(:position) ])
      activity_row(entry.fetch(:project_id), actor.fetch("id"), data.fetch("status") == "completed" ? "completed" : "created", "milestone", data.fetch("name"), now,
        trackable_type: "Milestone", trackable_id: milestone.fetch("id"), occurred_at: (11 - entry.fetch(:position)).days.ago)
    end
    item_rows = item_metadata.map do |entry|
      milestone_entry = entry.fetch(:milestone_entry)
      spec = milestone_entry.fetch(:spec)
      data = entry.fetch(:data)
      collaborator = spec[:member_role] == :collaborator ? spec[:collaborator] : nil
      actor = collaborator && (milestone_entry.fetch(:position) + entry.fetch(:position)).odd? ? collaborator : spec.fetch(:owner)
      item = items.fetch([ entry.fetch(:milestone_id), entry.fetch(:position) ])
      activity_row(milestone_entry.fetch(:project_id), actor.fetch("id"), data.fetch("completed") ? "completed" : "created", "item", data.fetch("name"), now,
        trackable_type: "MilestoneItem", trackable_id: item.fetch("id"), occurred_at: (10 - milestone_entry.fetch(:position)).days.ago + (entry.fetch(:position) - 1).hours)
    end
    project_rows = specs.map do |spec|
      project = projects.fetch(spec.fetch(:key))
      occurred_at = spec.fetch(:key) == :personal ? now - 3.seconds : now
      activity_row(project.fetch("id"), spec.dig(:owner, "id"), "created", "project", spec.dig(:source, "project_name"), now, occurred_at: occurred_at)
    end
    personal_spec = specs.find { |spec| spec.fetch(:key) == :personal }
    personal_project = projects.fetch(:personal)
    personal_activity_rows = [
      activity_row(personal_project.fetch("id"), personal_spec.dig(:owner, "id"), "uploaded", "PDF", "saas_app_requirements_test.pdf", now, occurred_at: now - 2.seconds),
      activity_row(personal_project.fetch("id"), personal_spec.dig(:owner, "id"), "uploaded", "CSV", "Jira-export.csv", now, occurred_at: now - 1.second),
      activity_row(personal_project.fetch("id"), personal_spec.dig(:owner, "id"), "created", "note", nil, now, occurred_at: now)
    ]
    ProjectActivity.insert_all!(
      milestone_rows + item_rows + project_rows + personal_activity_rows,
      returning: %w[id project_id user_id action subject detail occurred_at]
    ).to_a
  end

  def insert_demo_notifications(specs, projects, activities)
    specs_by_project_id = specs.index_by { |spec| projects.dig(spec.fetch(:key), "id") }
    users_by_id = specs.flat_map { |spec| [ spec[:owner], spec[:collaborator] ] }.compact.uniq { |user| user.fetch("id") }.index_by { |user| user.fetch("id") }

    rows = activities.flat_map do |activity_attributes|
      spec = specs_by_project_id.fetch(activity_attributes.fetch("project_id"))
      next [] if spec.fetch(:kind) == :personal_project

      activity = ProjectActivity.new(activity_attributes.slice("action", "subject", "detail"))
      actor = users_by_id.fetch(activity_attributes.fetch("user_id"))
      recipients = [ spec.fetch(:owner), spec[:collaborator] ].compact.uniq { |user| user.fetch("id") }

      recipients.filter_map do |recipient|
        next if recipient.fetch("id") == actor.fetch("id")

        {
          user_id: recipient.fetch("id"),
          project_id: activity_attributes.fetch("project_id"),
          project_activity_id: activity_attributes.fetch("id"),
          title: "#{actor.fetch("full_name")} #{activity.sentence}",
          created_at: activity_attributes.fetch("occurred_at"),
          updated_at: activity_attributes.fetch("occurred_at")
        }
      end
    end

    rows = rows.group_by { |row| row.fetch(:user_id) }.flat_map do |_user_id, user_rows|
      user_rows.max_by(5) { |row| row.fetch(:created_at) }
    end
    Notification.insert_all!(rows) if rows.any?
  end

  def activity_row(project_id, user_id, action, subject, detail, now, trackable_type: nil, trackable_id: nil, occurred_at: now)
    {
      project_id: project_id,
      user_id: user_id,
      action: action,
      subject: subject,
      detail: detail,
      trackable_type: trackable_type,
      trackable_id: trackable_id,
      occurred_at: occurred_at,
      created_at: now,
      updated_at: now
    }
  end

  def attach_demo_resources(projects, now)
    preview_image = Rails.root.join("public/icon.png").binread
    signalnest_dashboard = Rails.root.join("db/demo/signalnest-dashboard.png").binread
    saas_requirements = Rails.root.join("db/demo/saas_app_requirements_test.pdf").binread
    saas_jira_import = Rails.root.join("db/demo/Jira-export.csv").binread
    resource_specs = projects.flat_map do |key, project|
      project_id = project.fetch("id")
      requirements = if key == :personal
        { filename: "saas_app_requirements_test.pdf", content: saas_requirements }
      else
        { filename: "project-requirements.pdf", content: demo_requirements_pdf(project.fetch("slug").humanize) }
      end
      specs = [
        { project_id: project_id, filename: requirements.fetch(:filename), content_type: "application/pdf", content: requirements.fetch(:content) }
      ]
      unless key == :personal
        specs.unshift({ project_id: project_id, filename: "project-preview.png", content_type: "image/png", content: preview_image })
      end
      if key == :personal
        specs.unshift({ project_id: project_id, filename: "signalnest-dashboard.png", content_type: "image/png", content: signalnest_dashboard })
        specs << { project_id: project_id, filename: "Jira-export.csv", content_type: "text/csv", content: saas_jira_import }
      end
      specs
    end

    service = ActiveStorage::Blob.service
    blob_rows = resource_specs.map do |spec|
      spec.merge(key: SecureRandom.base58(28), checksum: Digest::MD5.base64digest(spec.fetch(:content)))
    end
    blob_rows.each { |row| service.upload(row.fetch(:key), StringIO.new(row.fetch(:content)), checksum: row.fetch(:checksum)) }
    inserted = ActiveStorage::Blob.insert_all!(blob_rows.map do |row|
      {
        key: row.fetch(:key), filename: row.fetch(:filename), content_type: row.fetch(:content_type),
        metadata: {}, service_name: service.name, byte_size: row.fetch(:content).bytesize,
        checksum: row.fetch(:checksum), created_at: now
      }
    end, returning: %w[id key])
    blob_ids = inserted.to_a.index_by { |blob| blob.fetch("key") }
    ActiveStorage::Attachment.insert_all!(blob_rows.map do |row|
      {
        name: "resources", record_type: "Project", record_id: row.fetch(:project_id),
        blob_id: blob_ids.fetch(row.fetch(:key)).fetch("id"), created_at: now
      }
    end)
  end

  def demo_requirements_pdf(project_name)
    safe_name = project_name.gsub(/[()\\]/) { |character| "\\#{character}" }
    stream = "BT /F1 20 Tf 72 720 Td (#{safe_name} Requirements) Tj 0 -36 Td /F1 12 Tf (Review milestones, complete deliverables, and share progress in deliverabl.) Tj ET"
    objects = [
      "<< /Type /Catalog /Pages 2 0 R >>",
      "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
      "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>",
      "<< /Length #{stream.bytesize} >>\nstream\n#{stream}\nendstream",
      "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
    ]
    document = +"%PDF-1.4\n"
    offsets = objects.map.with_index(1) do |object, number|
      document.bytesize.tap { document << "#{number} 0 obj\n#{object}\nendobj\n" }
    end
    xref_offset = document.bytesize
    document << "xref\n0 #{objects.size + 1}\n0000000000 65535 f \n"
    offsets.each { |offset| document << format("%010d 00000 n \n", offset) }
    document << "trailer\n<< /Size #{objects.size + 1} /Root 1 0 R >>\nstartxref\n#{xref_offset}\n%%EOF\n"
  end

  def realistic_demo_items(kind, index, completed: false)
    names = case kind
    when :client_project
      [ "Confirm stakeholder sign-off", "Document the client decision", "Share a progress update" ]
    when :coop_project
      [ "Confirm the owner", "Review the handoff together", "Record the team decision" ]
    else
      [ "Review the acceptance criteria", "Document what changed", "Plan the next step" ]
    end
    names.map.with_index { |name, item_index| { "name" => "#{name} · phase #{index + 1}", "completed" => completed || index.zero? || item_index.zero? && index == 1 } }
  end
end
