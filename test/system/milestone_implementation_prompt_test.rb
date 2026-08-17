require "application_system_test_case"

class MilestoneImplementationPromptTest < ApplicationSystemTestCase
  test "user can copy a persisted milestone implementation prompt" do
    user = users(:one)
    project = projects(:public_website)
    milestone = milestones(:authentication)
    generation = project.ai_generations.create!(
      user: user,
      feature: :milestone_implementation_prompt,
      status: :succeeded,
      generated_at: Time.current,
      completed_at: Time.current,
      request_payload: { milestone_id: milestone.id },
      result_payload: { prompt: "# Project\nBuild the authentication milestone." }
    )
    log_in(user)

    visit project_milestone_implementation_prompt_path(project, milestone, generation_id: generation.id)
    click_button "Copy prompt"

    assert_button "Copied"
    assert_text "Copied to clipboard."
  end

  private

  def log_in(user)
    visit new_user_session_path
    fill_in "Email", with: user.email
    fill_in "Password", with: "password123456789"
    click_button "Log in"
    assert_current_path dashboard_path
  end
end
