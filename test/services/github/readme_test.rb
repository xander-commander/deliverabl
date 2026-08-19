require "test_helper"

class Github::ReadmeTest < ActiveSupport::TestCase
  test "renders project truth as planned scope while excluding deferred and sensitive information" do
    project = projects(:public_website)
    requirements = <<~MARKDOWN
      ## Project overview

      A no-code campaign builder for small marketing teams.

      ## Target users

      - Marketers and small agencies

      ## Problem

      Teams need to create responsive campaigns without hand-coding HTML.

      ## Core requirements

      - Users visually compose reusable campaign sections
      - Users export production-ready HTML

      ## Key workflows

      - A marketer previews a campaign on desktop and mobile

      ## Constraints and considerations

      - Use Ruby on Rails, PostgreSQL, Hotwire, and Tailwind CSS
      - Use Stripe for subscription billing
      - API_KEY: sk-abcdefghijklmnopqrstuvwxyz123456
      - Contact owner@example.com for database access

      ## Deferred / later

      - AI-written campaign copy

      ## Open questions

      - Should campaigns support SMS?
    MARKDOWN

    readme = Github::Readme.new(project: project, requirements: requirements).render

    assert_includes readme, "# Website Refresh"
    assert_includes readme, "A no-code campaign builder"
    assert_includes readme, "Marketers and small agencies"
    assert_includes readme, "Users visually compose reusable campaign sections"
    assert_includes readme, "Ruby on Rails, PostgreSQL, Hotwire, and Tailwind CSS"
    assert_includes readme, "Stripe for subscription billing"
    assert_includes readme, "may not be implemented yet"
    assert_not_includes readme, "AI-written campaign copy"
    assert_not_includes readme, "support SMS"
    assert_not_includes readme, "sk-abcdefghijklmnopqrstuvwxyz123456"
    assert_not_includes readme, "owner@example.com"
    assert_not_includes readme, "Render"
  end
end
