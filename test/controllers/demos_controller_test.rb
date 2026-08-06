require "test_helper"

class DemosControllerTest < ActionDispatch::IntegrationTest
  test "visitor can open an editable demo without an account" do
    get demo_url

    assert_response :success
    assert_select "h1", "Build your personal demo project."
    assert_select "input[name='demo[project_name]']"
    assert_select "input[name='demo[milestones][0][name]']"
    assert_select "input[name='demo[milestones][3][name]']"
    assert_select "input[name='demo[milestones][0][items][0][name]']"
    assert_select "input[name='demo[milestones][0][completed_date]'][type='date']"
    assert_select "input[name='demo[milestones][1][target_date]'][type='date']"
    assert_select "option[selected][value='completed']"
    assert_select "option[selected][value='current']"
    assert_select "option[selected][value='upcoming']"
    assert_select "option[selected][value='later']"
    assert_select "a[href='#{root_path}']", text: /Back to landing page/
    assert_select "a[href='#{new_user_registration_path}']", text: /Sign up now/
    assert_select "input[type='file']", count: 0
    assert_select "button[data-action='demo-builder#addMilestone']", text: /Add another milestone/
    assert_select "button[data-action='demo-builder#addItem']", minimum: 4
    assert_select "template[data-demo-builder-target='milestoneTemplate']"
    assert_select "template[data-demo-builder-target='itemTemplate']"
    assert_select "body", text: /Photos and videos for this milestone/
    assert_select "body", text: /Media upload disabled in demo/
  end

  test "demo inputs render in the tracker without creating database records" do
    assert_no_difference([ "Project.count", "Milestone.count", "MilestoneItem.count" ]) do
      patch demo_url, params: {
        demo: {
          project_name: "My Great Product",
          context_name: "Personal SaaS",
          owner_name: "Taylor",
          deadline: "2026-12-15",
          milestones: {
            "0" => {
              name: "Plan the launch",
              status: "completed",
              completed_date: "2026-11-01",
              target_date: "",
              goal: "Know exactly what to ship.",
              items: {
                "0" => { name: "Choose the audience", completed: "1" },
                "1" => { name: "Write the offer", completed: "1" },
                "2" => { name: "Set the price", completed: "1" }
              }
            },
            "1" => {
              name: "Build the release",
              status: "current",
              completed_date: "",
              target_date: "2026-12-05",
              goal: "Put the product in customers' hands.",
              items: {
                "0" => { name: "Build checkout", completed: "1" },
                "1" => { name: "Run the tests", completed: "0" },
                "2" => { name: "Deploy production", completed: "0" }
              }
            }
          }
        }
      }
    end

    assert_redirected_to tracker_demo_url(type: "personal")
    follow_redirect!
    assert_response :success
    assert_select "h1", "My Great Product"
    assert_select "body", text: /Managed by Taylor/
    assert_select "body", text: /Plan the launch/
    assert_select "body", text: /Build checkout/
    assert_select "body", text: /December 15, 2026/
    assert_select "body", text: /Completed November 0?1, 2026/
    assert_select "body", text: /Target December 0?5, 2026/
    assert_select "input[type='file']", count: 0
    assert_select "body", text: /Photos and videos can be uploaded to this milestone/
  end

  test "demo tracker has an edit path and signup call to action" do
    get tracker_demo_url

    assert_response :success
    assert_select "a[href='#{demo_path(type: "personal")}']", text: /Edit demo/
    assert_select "a[href='#{new_user_registration_path}']", text: /Sign up now/, minimum: 1
    assert_select "a[href='#{root_path}']", text: /Landing page/, minimum: 1
    assert_select "section[aria-label='Demo milestone progress tracker']"
    assert_select "section[aria-label='Demo milestone progress tracker'] [role='progressbar'][aria-valuenow='31']"
    assert_select "section[aria-label='Demo milestone progress tracker'] [role='status']", text: /31% complete.*Milestone 2 of 4.*Target:/m
  end

  test "visitor can use a separate four milestone client project demo" do
    get demo_url(type: "client")

    assert_response :success
    assert_select "h1", "Build your client demo project."
    assert_select "input[name='demo[project_name]'][value='Acme website refresh']"
    assert_select "input[name='demo[client_email]'][value='hello@acmestudio.com']"
    assert_select "select[name='demo[source_type]']"
    assert_select "select[name='demo[role_type]']"
    assert_select "textarea[name='demo[project_summary]']", text: /faster, clearer website/
    assert_select "body", text: /Private client access/
    assert_select "input[name='demo[milestones][3][name]'][value='Launch and handoff']"
    assert_select "option[selected][value='completed']"
    assert_select "option[selected][value='current']"
    assert_select "option[selected][value='upcoming']"
    assert_select "option[selected][value='later']"
    assert_select "body", text: /Paid projects can upload progress photos or videos directly to every milestone/

    get tracker_demo_url(type: "client")

    assert_response :success
    assert_select "section[aria-label='Demo milestone progress tracker'] button", count: 4
    assert_select "section[aria-label='Demo milestone progress tracker'] button.demo-tracker-current", count: 1
    assert_select "section[aria-labelledby='demo-email-updates-heading'][aria-disabled='true']"
    assert_select "section[aria-labelledby='demo-email-updates-heading'] input[type='email'][disabled]"
    assert_select "section[aria-labelledby='demo-email-updates-heading'] button[disabled]", text: "Notify me"
    assert_select "body", text: /Client project demo/
    assert_select "body", text: /Discovery and direction/
    assert_select "body", text: /Design and build/
    assert_select "body", text: /Client review/
    assert_select "body", text: /Launch and handoff/
  end

  test "visitor can save additional milestones and milestone items" do
    milestones = 5.times.to_h do |index|
      item_count = index == 4 ? 4 : 1
      [ index.to_s, {
        name: "Milestone #{index + 1}",
        status: index == 1 ? "current" : "upcoming",
        target_date: "2027-01-#{index + 10}",
        goal: "Goal #{index + 1}",
        items: item_count.times.to_h { |item| [ item.to_s, { name: "Item #{index + 1}.#{item + 1}", completed: "0" } ] }
      } ]
    end

    patch demo_url, params: { demo: { project_type: "personal", project_name: "Growing demo", context_name: "Personal project", owner_name: "Taylor", deadline: "2027-02-01", milestones: milestones } }

    assert_redirected_to tracker_demo_url(type: "personal")
    follow_redirect!
    assert_select "section[aria-label='Demo milestone progress tracker'] button", count: 5
    assert_select "body", text: /Milestone 5/
    assert_select "body", text: /Item 5\.4/
  end
end
