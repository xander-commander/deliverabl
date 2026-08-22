require "test_helper"

class MilestoneImplementationPromptsControllerTest < ActionDispatch::IntegrationTest
  FakeClient = Struct.new(:payload, :calls) do
    def generate(**)
      self.calls = calls.to_i + 1
      Ai::Client::Result.new(data: payload, response_id: "resp_controller_prompt")
    end
  end

  RaisingClient = Struct.new(:error) do
    def generate(**)
      raise error
    end
  end

  test "creator generates reviews copies and regenerates a milestone prompt without modifying roadmap" do
    sign_in users(:one)
    project = projects(:public_website)
    milestone = milestones(:authentication)
    prompt = "# Project\nWebsite Refresh\n\n# Milestone to implement\nAuthentication\n\nInspect first and preserve working behavior."
    client = FakeClient.new({ "prompt" => prompt }, 0)
    original_roadmap = roadmap_snapshot(project)

    with_ai_client(client) do
      assert_difference("project.ai_generations.milestone_implementation_prompt.count", 1) do
        post project_milestone_implementation_prompt_url(project, milestone)
      end
    end

    generation = project.ai_generations.milestone_implementation_prompt.last
    assert_redirected_to project_milestone_implementation_prompt_url(project, milestone, generation_id: generation.id)
    assert_equal original_roadmap, roadmap_snapshot(project.reload)

    get project_milestone_implementation_prompt_url(project, milestone, generation_id: generation.id)
    assert_response :success
    assert_select "[data-testid='implementation-prompt-review'][data-controller='clipboard']"
    assert_select "textarea[readonly][data-clipboard-target='source']", text: /Website Refresh.*Authentication/m
    assert_select "button[data-action='clipboard#copy']", text: "Copy prompt"
    assert_select "[data-testid='implementation-prompt-actions']" do
      assert_select "form[action='#{project_milestone_implementation_prompt_path(project, milestone)}'][data-controller='generation-form']" do
        assert_select "input[value='Regenerate'][data-generation-form-target='button']"
        assert_select "[data-generation-form-target='overlay'][hidden]", text: /Regenerating your implementation prompt/
      end
      assert_select "button[data-action='clipboard#copy']", text: "Copy prompt"
    end

    with_ai_client(client) { post project_milestone_implementation_prompt_url(project, milestone) }
    assert_equal 2, client.calls
    assert_equal 2, project.ai_generations.milestone_implementation_prompt.count
    assert_equal original_roadmap, roadmap_snapshot(project.reload)
  end

  test "generation failure is recoverable and leaves roadmap unchanged" do
    sign_in users(:one)
    project = projects(:public_website)
    milestone = milestones(:authentication)
    original_roadmap = roadmap_snapshot(project)

    with_ai_client(RaisingClient.new(Ai::ProviderError.new("Provider unavailable"))) do
      post project_milestone_implementation_prompt_url(project, milestone)
    end

    assert_redirected_to friendly_project_url(project.creator.username, project.slug, open_milestone: milestone.id)
    follow_redirect!
    assert_select "[role='status']", text: /couldn't generate.*try again/i
    assert_predicate project.ai_generations.milestone_implementation_prompt.last, :failed?
    assert_equal original_roadmap, roadmap_snapshot(project.reload)
  end

  test "project workspace exposes generation and persisted review actions on individual milestones" do
    sign_in users(:one)
    project = projects(:public_website)
    milestone = milestones(:authentication)

    get friendly_project_url(project.creator.username, project.slug)
    assert_select "form[action='#{project_milestone_implementation_prompt_path(project, milestone)}'][data-controller='generation-form']" do
      assert_select "input[value='Generate implementation prompt'][data-generation-form-target='button']"
      assert_select "[data-generation-form-target='overlay'][hidden]", text: /Generating your implementation prompt/
    end

    generation = project.ai_generations.create!(
      user: users(:one), feature: :milestone_implementation_prompt, status: :succeeded,
      generated_at: Time.current, completed_at: Time.current,
      request_payload: { milestone_id: milestone.id }, result_payload: { prompt: "Saved prompt" }
    )
    get friendly_project_url(project.creator.username, project.slug)
    assert_select "a[href='#{project_milestone_implementation_prompt_path(project, milestone, generation_id: generation.id)}']", text: "Review implementation prompt"
  end

  test "a non-creator cannot view another user's generated implementation prompt" do
    project = projects(:public_website)
    milestone = milestones(:authentication)
    generation = project.ai_generations.create!(
      user: users(:one), feature: :milestone_implementation_prompt, status: :succeeded,
      generated_at: Time.current, completed_at: Time.current,
      request_payload: { milestone_id: milestone.id }, result_payload: { prompt: "Saved prompt" }
    )
    sign_in users(:two)

    # There is no more sharing/collaboration — a non-creator can't even find the
    # project by id, so this now 404s instead of redirecting to a restricted view.
    get project_milestone_implementation_prompt_url(project, milestone, generation_id: generation.id)

    assert_response :not_found
  end

  private

  def roadmap_snapshot(project)
    project.milestones.includes(:milestone_items).map do |milestone|
      [ milestone.id, milestone.name, milestone.status, milestone.milestone_items.map { |item| [ item.id, item.name, item.completed ] } ]
    end
  end

  def with_ai_client(client)
    original = Rails.application.config.x.ai.client_factory
    Rails.application.config.x.ai.client_factory = -> { client }
    yield
  ensure
    Rails.application.config.x.ai.client_factory = original
  end
end
