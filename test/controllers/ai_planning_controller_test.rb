require "test_helper"

class AiPlanningControllerTest < ActionDispatch::IntegrationTest
  setup do
    users(:one).github_installations.create!(installation_id: 30_001, account_id: 40_001, account_login: "one-github", account_type: "User", repository_selection: "all", permissions: { "administration" => "write", "contents" => "write" })
  end

  FakeClient = Struct.new(:payload) do
    def generate(**)
      Ai::Client::Result.new(data: payload, response_id: "resp_controller_test")
    end
  end

  CapturingClient = Struct.new(:payload, :input, :calls, :inputs) do
    def generate(input:, **)
      self.input = input
      self.inputs = Array(inputs) + [ input ]
      self.calls += 1
      Ai::Client::Result.new(data: payload, response_id: "resp_controller_selection_test")
    end
  end

  RaisingClient = Struct.new(:error) do
    def generate(**)
      raise error
    end
  end

  test "roadmap generation is queued once and remains visible through navigation reload and completion" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Background roadmap", project_kind: :personal_project)
    client = CapturingClient.new({
      "project_title" => "Background roadmap",
      "milestones" => [ { "name" => "Foundation", "items" => [ { "name" => "Create the foundation", "source_item_ids" => [] } ] } ]
    }, nil, 0)

    with_ai_client(client) do
      assert_enqueued_jobs 1, only: GenerateProjectPlanJob do
        post project_project_plan_url(project), params: { requirements: "Build a focused product" }
      end
      assert_redirected_to friendly_project_url(project.creator.username, project.slug)
      generation = project.ai_generations.project_plan.last
      assert_predicate generation, :pending?
      assert_equal 0, client.calls

      get friendly_project_url(project.creator.username, project.slug)
      assert_select "[data-testid='roadmap-generating']", text: /don’t need to stay on this page/i

      assert_no_difference("project.ai_generations.count") do
        post project_project_plan_url(project), params: { requirements: "Build it again" }
      end
      assert_response :unprocessable_content
      assert_equal 1, enqueued_jobs.count { |job| job[:job] == GenerateProjectPlanJob }

      perform_enqueued_jobs
      assert_equal 1, client.calls
    end

    generation = project.ai_generations.project_plan.last.reload
    assert_predicate generation, :succeeded?
    assert generation.result_payload.present?

    2.times do
      get friendly_project_url(project.creator.username, project.slug)
      assert_select "[data-testid='roadmap-ready']", text: /ready to review/i
    end
    assert_equal 1, project.ai_generations.project_plan.count

    get review_project_project_plan_url(project, generation_id: generation.id)
    assert_response :success
    assert_select "input[value='Foundation']"
  end

  test "failed and stale roadmap generations preserve existing work and can be retried" do
    sign_in users(:one)
    project = projects(:public_website)
    original_counts = [ project.milestones.count, project.milestones.joins(:milestone_items).count ]

    with_ai_client(RaisingClient.new(Ai::ProviderError.new("Provider unavailable"))) do
      post project_project_plan_url(project), params: { requirements: "Add a comprehensive roadmap" }
      perform_enqueued_jobs
    end

    failed = project.ai_generations.project_plan.last.reload
    assert_predicate failed, :failed?
    assert_equal original_counts, [ project.reload.milestones.count, project.milestones.joins(:milestone_items).count ]
    get friendly_project_url(project.creator.username, project.slug)
    assert_select "[data-testid='roadmap-failed']", text: /existing project is safe/i
    assert_select "[data-testid='roadmap-failed']", text: /roadmap service was temporarily unavailable/i
    assert_select "form[action='#{retry_project_project_plan_path(project)}']", text: /Try again/

    client = FakeClient.new({
      "project_title" => nil,
      "milestones" => [ { "name" => "Safe retry", "items" => [ { "name" => "Review retry result", "source_item_ids" => [] } ] } ]
    })
    with_ai_client(client) do
      post retry_project_project_plan_url(project), params: { generation_id: failed.id }
      assert_redirected_to friendly_project_url(project.creator.username, project.slug)
      perform_enqueued_jobs
    end
    assert_predicate project.ai_generations.project_plan.last.reload, :succeeded?

    stale = project.ai_generations.create!(
      user: users(:one), feature: :project_plan, status: :pending,
      generated_at: AiGeneration::PROJECT_PLAN_STALE_AFTER.ago - 1.second,
      request_payload: { requirements: "Stale work", document_ids: [] }
    )
    get friendly_project_url(project.creator.username, project.slug)
    assert_predicate stale.reload, :failed?
    assert_equal "generation_stalled", stale.error_code
  end

  test "creator can generate an initial plan without immediately creating milestones" do
    sign_in users(:one)
    client = FakeClient.new({
      "project_title" => "Mobile Launch",
      "milestones" => [ { "name" => "Prototype approved", "items" => [ { "name" => "Test the prototype" } ] } ]
    })

    assert_difference("Project.count", 1) do
      assert_no_difference("Milestone.count") do
        with_ai_client(client) do
          post project_plan_generations_url, params: {
            project: { name: "Mobile Project", project_kind: "personal_project", role_type: "developer" },
            requirements: "Build and validate a mobile prototype"
          }
          assert_enqueued_with(job: GenerateProjectPlanJob)
        end
      end
    end

    project = users(:one).projects.find_by!(name: "Mobile Project")
    assert_redirected_to friendly_project_url(project.creator.username, project.slug)
    assert_predicate project.ai_generations.last, :pending?
    with_ai_client(client) { perform_enqueued_jobs }
    get review_project_project_plan_url(project, generation_id: project.ai_generations.last.id)
    assert_response :success
    assert_select "a[href='#{friendly_project_path(project.creator.username, project.slug)}']", text: "← Back to project"
    assert_select "h1", text: /Does this structure look roughly right/
    assert_select "input[value='Prototype approved']"
    original_generation = project.ai_generations.last
    assert_select "form[action='#{apply_project_project_plan_path(project)}'][data-controller~='generation-form']" do
      assert_select "input[name='generation_id'][value='#{original_generation.id}']"
      assert_select "button[formaction='#{regenerate_project_project_plan_path(project)}'][data-generation-form-target='button']", text: "Regenerate"
      assert_select "[data-generation-form-target='overlay'][hidden]", text: /Regenerating your project plan/
    end

    assert_difference("project.ai_generations.project_plan.count", 1) do
      assert_enqueued_with(job: GenerateProjectPlanJob) do
        post regenerate_project_project_plan_url(project), params: { generation_id: original_generation.id }
      end
    end
    regenerated = project.ai_generations.project_plan.order(:id).last
    assert_redirected_to friendly_project_url(project.creator.username, project.slug)
    assert_equal original_generation.request_payload, regenerated.request_payload
  end

  test "generated project creation also requires GitHub connection" do
    users(:one).github_installations.find_each(&:mark_revoked!)
    sign_in users(:one)

    assert_no_difference("Project.count") do
      post project_plan_generations_url, params: {
        project: { name: "Blocked generated project", project_kind: "personal_project", role_type: "developer" },
        requirements: "Build a product"
      }
    end

    assert_redirected_to edit_user_registration_url(anchor: "github-connection")
  end

  test "project plan review renders milestone reordering controls" do
    sign_in users(:one)
    client = FakeClient.new({
      "project_title" => "Ordered Launch",
      "milestones" => [
        { "name" => "Foundation", "items" => [] },
        { "name" => "Core workflow", "items" => [] },
        { "name" => "Launch", "items" => [] }
      ]
    })

    with_ai_client(client) do
      post project_plan_generations_url, params: {
        project: { name: "Ordered Project", project_kind: "personal_project", role_type: "developer" },
        requirements: "Build and launch a SaaS"
      }
      perform_enqueued_jobs
    end

    project = users(:one).projects.find_by!(name: "Ordered Project")
    get review_project_project_plan_url(project, generation_id: project.ai_generations.last.id)
    assert_response :success
    assert_select "form[data-proposal-builder-reorderable-value='true']"
    assert_select "[aria-label='Reorder milestone']", count: 3
    assert_select "[data-proposal-group].relative.pl-12 > [aria-label='Reorder milestone'].absolute.left-0.flex-col", count: 3
    assert_select "[data-proposal-group] > section button[data-action='proposal-builder#removeGroup']", count: 3
    assert_select "button[aria-label='Move milestone up']", count: 3
    assert_select "button[aria-label='Move milestone down']", count: 3
    assert_select "button[aria-label='Move milestone up'][disabled]", count: 1
    assert_select "button[aria-label='Move milestone down'][disabled]", count: 1
    assert_select "button[aria-label='Move milestone up']:not([disabled])", count: 2
    assert_select "button[aria-label='Move milestone down']:not([disabled])", count: 2
  end

  test "requirements entry screens render the configured context limit" do
    sign_in users(:one)

    get new_project_url(project_kind: "personal_project", mode: "generated")
    assert_response :success
    assert_select "form[action='#{project_plan_generations_path}'][data-turbo='false'][data-controller='generation-form']"
    assert_select "textarea[name='requirements'][maxlength='#{Ai::GenerateProjectPlan::MAX_CONTEXT_LENGTH}']"

    project = projects(:public_website)
    get new_project_project_plan_url(project)
    assert_response :success
    assert_select "[data-testid='generation-requirements-tip'].text-blue-700", text: /clearer your project sources and notes.*more useful and accurate.*milestone plan/i
    assert_select "form[action='#{project_project_plan_path(project)}'][data-turbo='false'][data-controller='generation-form']" do
      assert_select "[data-generation-form-target='overlay'][role='status'][hidden]", text: /Starting your roadmap/
      assert_select "[data-generation-form-target='overlay']", text: /safely starting the background generation/
      assert_select "input[type='submit'][data-generation-form-target='button']"
      assert_select "[role='progressbar'][aria-label='Generation in progress']:not([aria-valuenow])"
      assert_select "[role='progressbar'] .animate-pulse.w-full"
    end
    assert_select "body", text: /\bAI\b/, count: 0
    assert_select "textarea[name='requirements'][maxlength='#{Ai::GenerateProjectPlan::MAX_CONTEXT_LENGTH}']"
    assert_select "textarea[name='requirements'][required]", count: 0
    assert_select "body", text: /No project sources uploaded\./
    assert_select "form[data-controller='file-picker']" do
      assert_select "input[name='requirements_document'][type='file'][accept*='application\/pdf'].sr-only"
      assert_select "label[for='requirements_document']", text: "Select file"
      assert_select "[data-file-picker-target='filename']", text: "No file selected"
      assert_select "input[type='submit'][value='Upload source'][disabled]"
    end
  end

  test "creator can upload project requirements and generate a plan from the PDF" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Document-backed plan", project_kind: :personal_project)
    upload = fixture_file_upload("project-requirements.pdf", "application/pdf", binary: true)

    assert_difference("project.resources.count", 1) do
      post upload_document_project_project_plan_url(project), params: { requirements_document: upload }
    end
    assert_redirected_to new_project_project_plan_url(project)

    document = project.reload.resources.attachments.last
    get new_project_project_plan_url(project)
    assert_response :success
    assert_select "input[name='requirements_document_id'][value='#{document.id}'][checked]"
    assert_select "body", text: /project-requirements\.pdf/
    assert_select "body", text: /1 source uploaded/
    assert_select "body", text: /Your project sources are uploaded and ready to use/
    assert_select "body", text: /Ready for planning/

    client = FakeClient.new({
      "project_title" => nil,
      "milestones" => [ { "name" => "Requirements approved", "items" => [] } ]
    })
    with_ai_client(client) do
      post project_project_plan_url(project), params: { requirements_document_id: document.id, requirements: "" }
      perform_enqueued_jobs
    end

    get review_project_project_plan_url(project, generation_id: project.ai_generations.last.id)
    assert_response :success
    assert_select "input[value='Requirements approved']"
  end

  test "creator can combine PDF and CSV documents in one project plan" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Combined requirements", project_kind: :personal_project)
    project.resources.attach(
      io: StringIO.new("placeholder"), filename: "brief.pdf", content_type: "application/pdf"
    )
    pdf = project.resources.attachments.last
    pdf.blob.update!(metadata: pdf.blob.metadata.merge(
      Ai::ExtractDocumentText::CACHE_VERSION_KEY => Ai::ExtractDocumentText::CACHE_VERSION,
      Ai::ExtractDocumentText::CACHE_TEXT_KEY => "Build client approvals"
    ))
    project.resources.attach(
      io: StringIO.new("Feature,Priority\nCSV exports,High"), filename: "backlog.csv", content_type: "text/csv"
    )
    csv = project.resources.attachments.last

    get new_project_project_plan_url(project)
    assert_select "input[name='requirements_document_ids[]'][type='checkbox']", count: 2
    assert_select "body", text: /Supported sources: PDF, CSV, and images/

    client = CapturingClient.new({
      "project_title" => nil,
      "milestones" => [ { "name" => "Requirements delivered", "items" => [] } ]
    }, nil, 0)
    with_ai_client(client) do
      post project_project_plan_url(project), params: { requirements_document_ids: [ pdf.id, csv.id ], requirements: "" }
      perform_enqueued_jobs
    end

    get review_project_project_plan_url(project, generation_id: project.ai_generations.last.id)
    assert_response :success
    assert_includes client.input, "Build client approvals"
    assert_includes client.input, "CSV exports | High"
  end

  test "creator can use an uploaded image as an initial project planning source" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Image-backed plan", project_kind: :personal_project)
    upload = Rack::Test::UploadedFile.new(Rails.root.join("public/icon.png"), "image/png")

    assert_difference("project.resources.count", 1) do
      post upload_document_project_project_plan_url(project), params: { requirements_document: upload }
    end

    image = project.reload.resources.attachments.last
    get new_project_project_plan_url(project)
    assert_response :success
    assert_select "input[name='requirements_document_id'][value='#{image.id}'][checked]"
    assert_select "body", text: /icon\.png.*PNG · Ready for planning/m

    client = CapturingClient.new({
      "project_title" => nil,
      "milestones" => [ { "name" => "Visible product experience", "items" => [ { "name" => "Build the visible interface", "source_item_ids" => [] } ] } ]
    }, nil, 0)
    with_ai_client(client) do
      post project_project_plan_url(project), params: { requirements_document_id: image.id, requirements: "" }
      perform_enqueued_jobs
    end

    get review_project_project_plan_url(project, generation_id: project.ai_generations.last.id)
    assert_response :success
    image_input = client.input.first.fetch(:content).find { |entry| entry[:type] == "input_image" }
    assert_match(/\Adata:image\/png;base64,/, image_input.fetch(:image_url))
    assert_select "input[value='Visible product experience']"
  end

  test "uploaded CSV can create later milestone proposals without a saved note" do
    sign_in users(:one)
    project = projects(:public_website)
    project.resources.attach(
      io: StringIO.new("Task,Owner\nPrepare launch email,Marketing"), filename: "follow-up.csv", content_type: "text/csv"
    )
    document = project.resources.attachments.last
    client = CapturingClient.new({
      "actionable_note_items" => [ { "id" => 1, "note_index" => 1, "text" => "Prepare launch email" } ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [ { "name" => "Launch communications", "items" => [ { "name" => "Prepare launch email", "source_item_ids" => [ 1 ] } ] } ],
      "already_represented" => []
    }, nil, 0)

    with_ai_client(client) do
      post project_milestone_proposal_url(project), params: { document_ids: [ document.id ] }
    end

    assert_response :success
    assert_includes client.input, "EVIDENCE 1"
    assert_includes client.input, "follow-up.csv"
    assert_includes client.input, "item: Prepare launch email"
    assert_select "input[value='Launch communications']"
    assert_equal [ document.id ], project.ai_generations.last.source_document_ids
  end

  test "uploaded image can remain supporting context without creating unsupported milestone work" do
    sign_in users(:one)
    project = projects(:public_website)
    project.resources.attach(
      io: File.open(Rails.root.join("public/icon.png")), filename: "product-dashboard.png", content_type: "image/png"
    )
    image = project.resources.attachments.last

    get project_url(project)
    assert_response :success
    assert_select "input[name='document_ids[]'][value='#{image.id}'][form='milestone-proposal-form']"
    assert_select "body", text: /Ready as supporting visual evidence/
    assert_select "body", text: /Images provide supporting visual evidence/

    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Confirm the represented product experience", "state" => "planned", "priority" => "normal", "source_evidence_ids" => [ 1 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [
        { "name" => "Product experience", "items" => [
          { "name" => "Confirm the represented product experience", "unified_work_item_ids" => [ 1 ] }
        ] }
      ],
      "already_represented" => [],
      "deferred_work_items" => [],
      "unclassified_work_items" => []
    }, nil, 0)

    with_ai_client(client) do
      post project_milestone_proposal_url(project), params: { document_ids: [ image.id ] }
    end

    assert_response :success
    image_input = client.inputs.first.first.fetch(:content).find { |entry| entry[:type] == "input_image" }
    assert_match(/\Adata:image\/png;base64,/, image_input.fetch(:image_url))
    assert_select "[data-testid='no-roadmap-changes']", text: /No milestone changes are needed/
    assert_select "input[value='Confirm the represented product experience']", count: 0
    assert_select "p", text: /product-dashboard\.png/, count: 0
    assert_equal [ image.id ], project.ai_generations.last.source_document_ids
  end

  test "project plan cannot use a document belonging to another project" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Local plan", project_kind: :personal_project)
    other_project = users(:one).projects.create!(name: "Other plan", project_kind: :personal_project)
    other_project.resources.attach(
      io: File.open(Rails.root.join("test/fixtures/files/project-requirements.pdf")),
      filename: "private-requirements.pdf",
      content_type: "application/pdf"
    )

    post project_project_plan_url(project), params: {
      requirements_document_id: other_project.resources.attachments.last.id,
      requirements: ""
    }

    assert_response :unprocessable_content
    assert_select "body", text: /Choose one or more PDF, CSV, or image sources uploaded to this project/
  end

  test "existing project plan can report that no roadmap changes are needed" do
    sign_in users(:one)
    project = projects(:public_website)
    client = FakeClient.new({ "project_title" => nil, "milestones" => [] })

    with_ai_client(client) do
      post project_project_plan_url(project), params: { requirements: "The current product still matches the brief" }
      perform_enqueued_jobs
    end

    get review_project_project_plan_url(project, generation_id: project.ai_generations.last.id)
    assert_response :success
    assert_select "[data-testid='no-project-plan-changes']", text: /No milestone changes are needed/
    assert_select "form[action='#{apply_project_project_plan_path(project)}']", count: 0
    assert_select "[data-testid='no-project-plan-changes'] form[action='#{regenerate_project_project_plan_path(project)}'] input[value='Regenerate']"
  end

  test "reviewed project plan is applied transactionally as normal records" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Draft plan", project_kind: :personal_project)

    assert_difference("Milestone.count", 2) do
      assert_difference("MilestoneItem.count", 2) do
        post apply_project_project_plan_url(project), params: {
          plan: {
            project_title: "Approved plan",
            milestones: {
              "0" => { name: "Design complete", items: { "0" => { name: "Approve layouts" } } },
              "1" => { name: "Launch ready", items: { "0" => { name: "Run launch QA" } } }
            }
          }
        }
      end
    end

    assert_redirected_to friendly_project_url(project.creator.username, "draft-plan")
    assert_equal "Draft plan", project.reload.name
    assert_equal [ 1, 2 ], project.reload.milestones.pluck(:position)
    assert_predicate project.milestones.first, :current?
    assert_predicate project.milestones.second, :upcoming?
  end

  test "applying the latest roadmap does not resurface an older failed generation" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Applied after retry", project_kind: :personal_project)
    project.ai_generations.create!(
      user: users(:one), feature: :project_plan, status: :failed,
      generated_at: 2.minutes.ago, completed_at: 2.minutes.ago,
      error_code: "invalid_response_error"
    )
    successful = project.ai_generations.create!(
      user: users(:one), feature: :project_plan, status: :succeeded,
      generated_at: 1.minute.ago, completed_at: 1.minute.ago,
      result_payload: {
        project_title: "Applied after retry",
        milestones: [ { name: "Ready plan", items: [ { name: "Apply the accepted roadmap" } ] } ]
      }
    )

    post apply_project_project_plan_url(project), params: {
      plan: {
        generation_id: successful.id,
        project_title: "Applied after retry",
        milestones: { "0" => { name: "Ready plan", items: { "0" => { name: "Apply the accepted roadmap" } } } }
      }
    }

    assert_redirected_to friendly_project_url(project.creator.username, project.slug)
    assert_predicate successful.reload, :applied_at?

    get friendly_project_url(project.creator.username, project.slug)
    assert_response :success
    assert_select "[data-testid='roadmap-failed']", count: 0

    get new_project_project_plan_url(project)
    assert_response :success
    assert_select "[data-testid='roadmap-failed']", count: 0
  end

  test "applying the same sourced roadmap repeatedly is idempotent and refresh-stable" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Launch my SaaS", project_kind: :personal_project)
    source = [ {
      document_id: 44, filename: "signalnest_jira_import.csv", row_number: 2,
      source_item: "Email/password authentication", imported_status: "Done", completed: true,
      reason: "Included from the CSV and grouped under Account access"
    } ]
    params = {
      plan: {
        project_title: "Unapproved AI title",
        milestones: {
          "0" => { name: "Account access", items: { "0" => { name: "Email/password authentication", source_references_json: source.to_json } } }
        }
      }
    }

    post apply_project_project_plan_url(project), params: params
    assert_redirected_to friendly_project_url(project.creator.username, "launch-my-saas")
    counts = [ project.reload.milestones.count, project.milestones.joins(:milestone_items).count ]
    progress = project.progress_percentage

    assert_no_difference([ "Milestone.count", "MilestoneItem.count" ]) do
      post apply_project_project_plan_url(project), params: params
    end

    assert_equal counts, [ project.reload.milestones.count, project.milestones.joins(:milestone_items).count ]
    assert_equal progress, project.progress_percentage
    assert_equal "Launch my SaaS", project.name
    assert_predicate project.milestones.sole, :completed?
    assert_predicate project.milestones.sole.milestone_items.sole, :completed?

    2.times do
      get friendly_project_url(project.creator.username, project.slug, open_milestone: project.milestones.sole.id)
      assert_response :success
      assert_select "[data-testid='deliverable-source']", count: 0
      assert_select "body", text: /1\/1 done/
      get client_project_url(project.share_token)
      assert_response :success
      assert_select "[role='progressbar'][aria-valuenow='100']"
      assert_select "body", text: /Email\/password authentication.*Done/m
      assert_select "body", text: /row 2/, count: 0
    end
  end

  test "saved notes generate a review and remain after applying it" do
    sign_in users(:one)
    project = projects(:public_website)
    note = project.project_notes.create!(user: users(:one), body: "Write the launch email")
    unselected_note = project.project_notes.create!(user: users(:one), body: "Keep this unrelated brainstorm private")
    client = CapturingClient.new({
      "existing_milestone_suggestions" => [ { "milestone_id" => milestones(:setup).id, "items" => [ { "name" => "Write launch email" } ] } ],
      "new_milestones" => [ { "name" => "Release ready", "items" => [ { "name" => "Run launch QA" } ] } ]
    }, nil, 0)

    with_ai_client(client) do
      post project_milestone_proposal_url(project), params: { note_ids: [ note.id ] }
    end
    assert_response :success
    assert_includes client.input, note.body
    assert_not_includes client.input, unselected_note.body
    assert_select "body", text: /Existing milestone.*Project setup/m
    assert_select "input[value='Write launch email']"
    assert_select "input.proposal-apply-action[type='submit'][value='Apply proposal']", count: 1
    generation = project.ai_generations.milestone_proposal.last
    assert_select "form[action='#{project_milestone_proposal_path(project)}'][data-controller='generation-form']" do
      assert_select "input[name='note_ids[]'][value='#{note.id}']"
      assert_select "input[name='note_ids[]'][value='#{unselected_note.id}']", count: 0
      assert_select "input[value='Regenerate'][data-generation-form-target='button']"
      assert_select "[data-generation-form-target='overlay'][hidden]", text: /Regenerating your milestone proposal/
    end
    assert_select "[data-testid='milestone-proposal-actions']" do
      assert_select "a", text: "Reject proposal"
      assert_select "form[action='#{project_milestone_proposal_path(project)}'] input[value='Regenerate']"
      assert_select "input.proposal-apply-action[value='Apply proposal'][form='milestone-proposal-apply-form']"
    end
    assert_select "form#milestone-proposal-apply-form form", count: 0
    assert_equal [ note.id ], generation.source_note_ids

    assert_difference("Milestone.count", 1) do
      assert_difference("MilestoneItem.count", 2) do
        post apply_project_milestone_proposal_url(project), params: {
          proposal: {
            existing_milestone_suggestions: {
              "0" => { milestone_id: milestones(:setup).id, milestone_name: "Project setup", items: { "0" => { name: "Write launch email" } } }
            },
            new_milestones: { "0" => { name: "Release ready", items: { "0" => { name: "Run launch QA" } } } }
          }
        }
      end
    end

    assert_equal "Write the launch email", note.reload.body
    assert_equal "Keep this unrelated brainstorm private", unselected_note.reload.body
  end

  test "fresh sourced proposal review hides provenance and redundant new item badges" do
    sign_in users(:one)
    project = users(:one).projects.create!(name: "Generated requirements review", project_kind: :personal_project)
    project.resources.attach(io: StringIO.new("pdf"), filename: "generated-requirements.pdf", content_type: "application/pdf")
    requirements = project.resources.attachments.last
    requirements.blob.update!(metadata: requirements.blob.metadata.merge(
      Ai::ExtractDocumentText::CACHE_VERSION_KEY => Ai::ExtractDocumentText::CACHE_VERSION,
      Ai::ExtractDocumentText::CACHE_TEXT_KEY => "Teams can create accounts and invite collaborators."
    ))
    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Create team accounts", "state" => "planned", "priority" => "high", "source_evidence_ids" => [ 1 ] },
        { "id" => 2, "name" => "Invite collaborators", "state" => "planned", "priority" => "normal", "source_evidence_ids" => [ 1 ] }
      ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [ { "name" => "Teams get started", "items" => [
        { "name" => "Create team accounts", "unified_work_item_ids" => [ 1 ] },
        { "name" => "Invite collaborators", "unified_work_item_ids" => [ 2 ] }
      ] } ],
      "already_represented" => [], "deferred_work_items" => [], "unclassified_work_items" => []
    }, nil, 0)

    with_ai_client(client) do
      post project_milestone_proposal_url(project), params: { document_ids: [ requirements.id ] }
    end

    assert_response :success
    assert_select "input[value='Create team accounts']"
    assert_select "input[value='Invite collaborators']"
    assert_select "[data-proposal-state-badge]", count: 0
    assert_select "input[type='hidden'][name$='[source_references_json]'][value*='generated-requirements.pdf']", count: 2
    assert_select "p", text: /generated-requirements\.pdf/, count: 0
  end

  test "existing roadmap review keeps meaningful mixed reconciliation states visible and applies safely" do
    sign_in users(:one)
    project = projects(:public_website)
    existing_item = milestone_items(:repository)
    note = project.project_notes.create!(user: users(:one), body: "Keep the repository and add launch communications")
    client = CapturingClient.new({
      "actionable_note_items" => [
        { "id" => 1, "note_index" => 1, "text" => existing_item.name },
        { "id" => 2, "note_index" => 1, "text" => "Publish launch communications" }
      ],
      "existing_milestone_suggestions" => [ { "milestone_id" => milestones(:setup).id, "items" => [
        { "name" => existing_item.name, "source_item_ids" => [ 1 ] }
      ] } ],
      "new_milestones" => [ { "name" => "Launch ready", "items" => [
        { "name" => "Publish launch communications", "source_item_ids" => [ 2 ] }
      ] } ],
      "already_represented" => []
    }, nil, 0)

    with_ai_client(client) do
      post project_milestone_proposal_url(project), params: { note_ids: [ note.id ] }
    end

    assert_response :success
    assert_select "[data-proposal-state-badge]", count: 2
    assert_select "[data-proposal-state-badge]", text: "Existing", count: 1
    assert_select "[data-proposal-state-badge]", text: "New", count: 1
    assert_select "input[type='hidden'][name$='[target_item_id]'][value='#{existing_item.id}']", count: 1

    assert_difference("Milestone.count", 1) do
      assert_difference("MilestoneItem.count", 1) do
        post apply_project_milestone_proposal_url(project), params: {
          proposal: {
            existing_milestone_suggestions: { "0" => {
              milestone_id: milestones(:setup).id,
              milestone_name: milestones(:setup).name,
              items: { "0" => { name: existing_item.name, operation: "Existing", target_item_id: existing_item.id,
                target_milestone_id: milestones(:setup).id } }
            } },
            new_milestones: { "0" => { name: "Launch ready", operation: "New", items: {
              "0" => { name: "Publish launch communications", operation: "New" }
            } } }
          }
        }
      end
    end

    assert_predicate existing_item.reload, :completed?
    assert project.reload.milestones.joins(:milestone_items).exists?(milestone_items: { name: "Publish launch communications" })
  end

  test "saved notes proposal uses only the selected project notes and counts once" do
    sign_in users(:one)
    project = projects(:public_website)
    selected_one = project.project_notes.create!(user: users(:one), body: "Selected launch email work")
    unselected = project.project_notes.create!(user: users(:one), body: "Unselected old brainstorming")
    selected_two = project.project_notes.create!(user: users(:one), body: "Selected customer follow-up")
    client = CapturingClient.new({
      "existing_milestone_suggestions" => [ { "milestone_id" => milestones(:setup).id, "items" => [ { "name" => "Write launch email" } ] } ],
      "new_milestones" => []
    }, nil, 0)

    assert_difference("project.ai_generations.count", 1) do
      with_ai_client(client) do
        post project_milestone_proposal_url(project), params: { note_ids: [ selected_one.id, selected_two.id ] }
      end
    end

    assert_response :success
    assert_equal 1, client.calls
    assert_includes client.input, selected_one.body
    assert_includes client.input, selected_two.body
    assert_not_includes client.input, unselected.body
  end

  test "saved notes review surfaces work already represented by an existing milestone item" do
    sign_in users(:one)
    project = projects(:public_website)
    existing_item = milestones(:setup).milestone_items.first
    note = project.project_notes.create!(user: users(:one), body: "Already covered: #{existing_item.name}")
    client = CapturingClient.new({
      "actionable_note_items" => [ { "id" => 1, "note_index" => 1, "text" => existing_item.name } ],
      "existing_milestone_suggestions" => [],
      "new_milestones" => [],
      "already_represented" => [ {
        "source_item_ids" => [ 1 ],
        "milestone_id" => milestones(:setup).id,
        "milestone_item_id" => existing_item.id
      } ]
    }, nil, 0)

    with_ai_client(client) do
      post project_milestone_proposal_url(project), params: { note_ids: [ note.id ] }
    end

    assert_response :success
    assert_select "body", text: /Already on your plan.*#{Regexp.escape(existing_item.name)}.*#{Regexp.escape(milestones(:setup).name)}/m
    assert_select "input[type='text']", count: 0
    assert_equal "Already covered: #{existing_item.name}", note.reload.body
  end

  test "minor confirming note returns a clean no-change review" do
    sign_in users(:one)
    project = projects(:public_website)
    note = project.project_notes.create!(user: users(:one), body: "The existing blue dashboard matches what I expected.")
    client = FakeClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Existing dashboard appearance confirmed", "state" => "context", "priority" => "normal", "source_evidence_ids" => [ 1 ] }
      ],
      "existing_milestone_suggestions" => [], "new_milestones" => [], "already_represented" => [],
      "deferred_work_items" => [], "unclassified_work_items" => []
    })

    with_ai_client(client) do
      post project_milestone_proposal_url(project), params: { note_ids: [ note.id ] }
    end

    assert_response :success
    assert_select "[data-testid='no-roadmap-changes']", text: /No milestone changes are needed/
    assert_select "form[action='#{apply_project_milestone_proposal_path(project)}']", count: 0
    assert_select "[data-testid='no-roadmap-changes'] form[action='#{project_milestone_proposal_path(project)}'] input[value='Regenerate']"
    assert_select "body", text: /smallest meaningful delta/i, count: 0
  end

  test "confirming screenshot can produce a clean no-change review" do
    sign_in users(:one)
    project = projects(:public_website)
    project.resources.attach(io: File.open(Rails.root.join("public/icon.png")), filename: "current-dashboard.png", content_type: "image/png")
    image = project.resources.attachments.last
    client = CapturingClient.new({
      "unified_work_items" => [
        { "id" => 1, "name" => "Current dashboard visual context", "state" => "context", "priority" => "normal", "source_evidence_ids" => [ 1 ] }
      ],
      "existing_milestone_suggestions" => [], "new_milestones" => [], "already_represented" => [],
      "deferred_work_items" => [], "unclassified_work_items" => []
    }, nil, 0)

    with_ai_client(client) do
      post project_milestone_proposal_url(project), params: { document_ids: [ image.id ] }
    end

    assert_response :success
    assert_select "[data-testid='no-roadmap-changes']", text: /No milestone changes are needed/
    image_input = client.inputs.first.first.fetch(:content).find { |entry| entry[:type] == "input_image" }
    assert_match(/\Adata:image\/png;base64,/, image_input.fetch(:image_url))
  end

  test "saved notes proposal requires an explicit selection before provider use" do
    sign_in users(:one)
    project = projects(:public_website)
    project.project_notes.create!(user: users(:one), body: "Available but not selected")
    client = CapturingClient.new({}, nil, 0)

    assert_no_difference("project.ai_generations.count") do
      with_ai_client(client) do
        post project_milestone_proposal_url(project)
      end
    end

    assert_redirected_to friendly_project_url(project.creator.username, project.slug)
    assert_equal "Select at least one saved note to generate a milestone proposal.", flash[:alert]
    assert_equal 0, client.calls
  end

  test "saved notes proposal rejects a note id from another project before provider use" do
    sign_in users(:one)
    project = projects(:public_website)
    local_note = project.project_notes.create!(user: users(:one), body: "Local work")
    foreign_note = projects(:private_app).project_notes.create!(user: users(:one), body: "Private project work")
    client = CapturingClient.new({}, nil, 0)

    assert_no_difference("project.ai_generations.count") do
      with_ai_client(client) do
        post project_milestone_proposal_url(project), params: { note_ids: [ local_note.id, foreign_note.id ] }
      end
    end

    assert_redirected_to friendly_project_url(project.creator.username, project.slug)
    assert_equal "One or more selected notes are not part of this project.", flash[:alert]
    assert_equal 0, client.calls
  end

  test "saved notes proposal rejects a malformed note id before provider use" do
    sign_in users(:one)
    project = projects(:public_website)
    client = CapturingClient.new({}, nil, 0)

    assert_no_difference("project.ai_generations.count") do
      with_ai_client(client) do
        post project_milestone_proposal_url(project), params: { note_ids: [ "not-a-note-id" ] }
      end
    end

    assert_redirected_to friendly_project_url(project.creator.username, project.slug)
    assert_equal "One or more selected notes are not part of this project.", flash[:alert]
    assert_equal 0, client.calls
  end

  test "creator can generate one additional milestone without requirements or saved notes" do
    sign_in users(:one)
    project = projects(:public_website)
    client = FakeClient.new({
      "milestone" => {
        "name" => "Launch feedback reviewed",
        "items" => [ { "name" => "Collect launch feedback" }, { "name" => "Prioritize follow-up work" } ]
      }
    })

    with_ai_client(client) do
      post project_milestone_proposal_url(project), params: { source: "project" }
    end

    assert_response :success
    assert_select "h1", text: "Add one new milestone"
    assert_select "input[name='proposal[kind]'][value='additional_milestone']"
    assert_select "input[value='Launch feedback reviewed']"
    assert_select "input[type='submit'][value='Add milestone']"
    assert project.ai_generations.last.additional_milestone?

    assert_difference("project.milestones.count", 1) do
      post apply_project_milestone_proposal_url(project), params: {
        proposal: {
          kind: "additional_milestone",
          existing_milestone_suggestions: {},
          new_milestones: {
            "0" => {
              name: "Launch feedback reviewed",
              items: { "0" => { name: "Collect launch feedback" }, "1" => { name: "Prioritize follow-up work" } }
            }
          }
        }
      }
    end

    assert_redirected_to friendly_project_url(project.creator.username, project.slug)
    assert_equal "New milestone added. You can keep editing it anytime.", flash[:notice]
  end

  test "proposal apply rejects a milestone from another project without partial changes" do
    sign_in users(:one)
    project = projects(:public_website)
    foreign_milestone = projects(:private_app).milestones.first

    assert_no_difference([ "Milestone.count", "MilestoneItem.count" ]) do
      post apply_project_milestone_proposal_url(project), params: {
        proposal: {
          existing_milestone_suggestions: { "0" => { milestone_id: foreign_milestone.id, items: { "0" => { name: "Cross-project item" } } } },
          new_milestones: { "0" => { name: "Should roll back", items: [] } }
        }
      }
    end

    assert_response :unprocessable_content
    assert_select "body", text: /not part of this project/
  end


  private

  def with_ai_client(client)
    original = Rails.application.config.x.ai.client_factory
    original_roadmap = Rails.application.config.x.ai.roadmap_client_factory
    Rails.application.config.x.ai.client_factory = ->(**) { client }
    Rails.application.config.x.ai.roadmap_client_factory = ->(**) { client }
    yield
  ensure
    Rails.application.config.x.ai.client_factory = original
    Rails.application.config.x.ai.roadmap_client_factory = original_roadmap
  end
end
