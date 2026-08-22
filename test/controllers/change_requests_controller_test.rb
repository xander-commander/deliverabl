require "test_helper"

class ChangeRequestsControllerTest < ActionDispatch::IntegrationTest
  test "creator submits a change request" do
    project = projects(:public_website)
    sign_in users(:one)

    assert_difference -> { project.change_requests.count }, 1 do
      post project_change_requests_url(project), params: { change_request: { kind: "feature", description: "Add a dark mode toggle.", desired_outcome: "Users can switch themes from settings." } }
    end

    assert_redirected_to project_url(project)
    change_request = project.change_requests.last
    assert_equal "feature", change_request.kind
    assert_equal users(:one), change_request.user
  end

  test "rejects a blank request" do
    project = projects(:public_website)
    sign_in users(:one)

    assert_no_difference -> { project.change_requests.count } do
      post project_change_requests_url(project), params: { change_request: { kind: "fix", description: "" } }
    end

    assert_redirected_to project_url(project)
  end

  test "attaches the selected project notes to the new change request" do
    project = projects(:public_website)
    note = project.project_notes.create!(user: users(:one), body: "Customers can't find the export button")
    sign_in users(:one)

    post project_change_requests_url(project), params: { change_request: { kind: "fix", description: "Fix the export flow", note_ids: [ note.id ] } }

    assert_equal [ note ], project.change_requests.last.project_notes
  end

  test "the dashboard offers checking one or more existing project notes without altering the description field" do
    project = projects(:public_website)
    project.update!(autonomous_build_enabled: true)
    note_one = project.project_notes.create!(user: users(:one), body: "Customers can't find the export button")
    note_two = project.project_notes.create!(user: users(:one), body: "Add a bulk delete action")
    sign_in users(:one)

    get project_url(project)

    assert_response :success
    assert_select "textarea#change_request_description_fix"
    assert_select "input[type='checkbox'][name='change_request[note_ids][]'][value='#{note_one.id}']"
    assert_select "input[type='checkbox'][name='change_request[note_ids][]'][value='#{note_two.id}']"
  end

  test "no kind's questions (or the rest of the form) show until the user picks one" do
    project = projects(:public_website)
    project.update!(autonomous_build_enabled: true)
    sign_in users(:one)

    get project_url(project)

    assert_response :success
    assert_select "input[type='radio'][name='change_request[kind]'][checked]", count: 0
    assert_select "div[data-kind-fields='fix'][hidden] textarea[disabled]", minimum: 1
    assert_select "div[data-kind-fields='feature'][hidden] textarea[disabled]", minimum: 1
    assert_select "div[data-kind-fields='design'][hidden] textarea[disabled]", minimum: 1
    assert_select "#change-request-rest[hidden]"
    assert_select "textarea#change_request_inspiration_reference_design"
    assert_select "textarea#change_request_inspiration_reference_feature"
  end

  FakeHttp = Struct.new(:responses) do
    def request(_req) = responses.shift
  end

  def http_response(klass, body)
    response = klass.new("1.1", klass.name.demodulize.match?(/OK/) ? "200" : "200", "")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, JSON.generate(body))
    response
  end

  def stub_net_http(*responses)
    http = FakeHttp.new(responses)
    original_start = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) { |*, **, &block| block.call(http) }
    yield
  ensure
    Net::HTTP.define_singleton_method(:start, original_start)
  end

  def openai_response(summary:, item_names:)
    {
      "id" => "resp_test", "status" => "completed", "model" => "gpt-4.1", "usage" => { "input_tokens" => 100, "output_tokens" => 20 },
      "output" => [ { "type" => "message", "content" => [ { "type" => "output_text", "text" => JSON.generate({ "summary" => summary, "item_names" => item_names }) } ] } ]
    }
  end

  test "scope summarizes the request and marks it scoped" do
    project = projects(:public_website)
    change_request = project.change_requests.create!(user: project.creator, kind: "fix", description: "The export button does nothing")
    sign_in project.creator
    original_api_key = ENV["OPENAI_API_KEY"]
    ENV["OPENAI_API_KEY"] = "test-key"

    stub_net_http(http_response(Net::HTTPOK, openai_response(summary: "Fix the export button.", item_names: [ "Wire it to the CSV download" ]))) do
      post scope_project_change_request_url(project, change_request)
    end

    assert_redirected_to project_path(project)
    change_request.reload
    assert change_request.scoped?
    assert_equal "Fix the export button.", change_request.scope_summary
    assert_equal [ "Wire it to the CSV download" ], change_request.scoped_item_names
  ensure
    original_api_key.nil? ? ENV.delete("OPENAI_API_KEY") : ENV["OPENAI_API_KEY"] = original_api_key
  end

  test "approve refuses to start checkout while the project is still building" do
    project = projects(:public_website)
    project.create_autonomous_build!(state: :building)
    change_request = project.change_requests.create!(user: project.creator, kind: "fix", description: "Broken link", scope_summary: "Fix the link", scoped_item_names: [ "Point it at the right page" ], status: :scoped)
    sign_in project.creator

    post approve_project_change_request_url(project, change_request)

    assert_redirected_to project_path(project)
    assert_no_difference "Purchase.count" do
      follow_redirect!
    end
  end

  test "approve starts a Stripe Checkout Session once the project is ready" do
    project = projects(:public_website)
    project.create_autonomous_build!(state: :ready, ready_at: Time.current)
    change_request = project.change_requests.create!(user: project.creator, kind: "fix", description: "Broken link", scope_summary: "Fix the link", scoped_item_names: [ "Point it at the right page" ], status: :scoped)
    sign_in project.creator
    Rails.application.config.x.stripe.secret_key = "sk_test_123"

    stub_net_http(http_response(Net::HTTPOK, { "id" => "cs_step_1", "url" => "https://checkout.stripe.com/cs_step_1" })) do
      assert_difference "Purchase.count", 1 do
        post approve_project_change_request_url(project, change_request)
      end
    end

    assert_redirected_to "https://checkout.stripe.com/cs_step_1"
  end

  test "the approve button submits a full page load, not a Turbo fetch, so the redirect to Stripe's hosted page actually works" do
    project = projects(:public_website)
    project.update!(autonomous_build_enabled: true)
    change_request = project.change_requests.create!(user: project.creator, kind: "fix", description: "Broken link", scope_summary: "Fix the link", scoped_item_names: [ "Point it at the right page" ], status: :scoped)
    sign_in project.creator

    get project_path(project)

    assert_select "form[action='#{approve_project_change_request_path(project, change_request)}'][data-turbo='false']"
  end
end
