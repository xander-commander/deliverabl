require "test_helper"

class PagesControllerTest < ActionDispatch::IntegrationTest
  test "should get home" do
    get pages_home_url
    assert_response :success
    assert_select "title", text: "ProjectTracker — A simple project status page for your clients"
    assert_select "h1", text: /Keep clients/
    assert_select "body", text: /Public links or protected client access/
    assert_select "body", text: /first project is free/i, count: 0
    assert_select "body", text: /\$100/, count: 0
    assert_select "body", text: /read-only page/
    assert_select "body", text: /Subscribe by email/
    assert_select "body", text: /make it private and invite the client to sign in/
    assert_select "[aria-label='Project milestones'] > div", count: 5
    assert_select "[aria-label='Project milestones'] [aria-current='step']", count: 1
    assert_select "h2", text: /Quick update.*never just a quick update/
    assert_select "body", text: /10 hrs/
    assert_select "body", text: /Illustrative example/
    assert_select "section[aria-labelledby='testimonials-heading'] figure", count: 4
    assert_select "section[aria-labelledby='testimonials-heading'] figcaption", text: /Maya R\./
    assert_select "section[aria-labelledby='testimonials-heading'] figcaption", text: /Elena M\./
    assert_select "body", text: /Collab/, count: 0
  end
end
